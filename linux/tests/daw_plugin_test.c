// The DAW plugin as a DAW sees it: a small CLAP host loads build/daw-plugin/Zyxdrasil.clap
// and plays it in real time (44.1 kHz, buffers of 512), with a tone in and a note.
//
//   daw_plugin_test <Zyxdrasil.clap>          against a stand-in bridge (UDP, a port of its
//                                             own): the plugin's side alone, no JACK
//   daw_plugin_test <Zyxdrasil.clap> --live S against Zyxdrasil's own bridge, for S seconds:
//                                             prints what came back
//
// With the stand-in, which answers every block with its sound at half: the track passes
// through while nobody answers; then the answer comes exactly the plugin's latency late;
// the note and the stop arrive; and when the answers end, the track passes through again.

#include <arpa/inet.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include <clap/clap.h>

#include "daw_link.h"

#define RATE 44100
#define FRAMES 512
#define TONE 330.0

static int fails;

static void check(int ok, const char *what) {
    if (!ok) {
        fails++;
        printf("FAIL %s\n", what);
    }
}

//// the stand-in bridge

static struct {
    int fd;
    atomic_bool answering, quit;
    atomic_int notes_on;   // note-ons heard
    atomic_int stops;
    atomic_long blocks;
} stand_in;

static void *stand_in_main(void *arg) {
    (void)arg;
    uint8_t datagram[DAWLINK_MOST_BYTES];
    while (!atomic_load(&stand_in.quit)) {
        struct sockaddr_in plugin;
        socklen_t size = sizeof plugin;
        ssize_t got = recvfrom(stand_in.fd, datagram, sizeof datagram, 0, (struct sockaddr *)&plugin, &size);
        dawlink_head_t h;
        if (got < (ssize_t)sizeof h) {
            continue;
        }
        memcpy(&h, datagram, sizeof h);
        if (dawlink_check(&h, (long)got) != 0) {
            continue;
        }
        if (h.what == DAWLINK_MIDI) {
            for (int i = 0; i + 2 < h.count; i++) {
                const uint8_t *m = datagram + sizeof h + i;
                if ((m[0] & 0xf0) == 0x90 && m[1] == 60 && m[2] == 100) {
                    atomic_fetch_add(&stand_in.notes_on, 1);
                }
            }
        } else if (h.what == DAWLINK_STOP) {
            atomic_fetch_add(&stand_in.stops, 1);
        } else if (h.what == DAWLINK_SOUND && atomic_load(&stand_in.answering)) {
            float frames[DAWLINK_FRAMES * 2];
            memcpy(frames, datagram + sizeof h, sizeof frames);
            for (int i = 0; i < DAWLINK_FRAMES * 2; i++) {
                frames[i] *= 0.5f;
            }
            memcpy(datagram + sizeof h, frames, sizeof frames);
            sendto(stand_in.fd, datagram, DAWLINK_SOUND_BYTES, 0, (struct sockaddr *)&plugin, size);
            atomic_fetch_add(&stand_in.blocks, 1);
        }
    }
    return NULL;
}

// on a free port of 127.0.0.1; the plugin is told it through ZYXDRASIL_DAW_PORT
static pthread_t stand_in_start(void) {
    stand_in.fd = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in here = {.sin_family = AF_INET};
    here.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    bind(stand_in.fd, (struct sockaddr *)&here, sizeof here);
    socklen_t size = sizeof here;
    getsockname(stand_in.fd, (struct sockaddr *)&here, &size);
    struct timeval tick = {0, 100000};
    setsockopt(stand_in.fd, SOL_SOCKET, SO_RCVTIMEO, &tick, sizeof tick);
    char port[16];
    snprintf(port, sizeof port, "%u", ntohs(here.sin_port));
    setenv("ZYXDRASIL_DAW_PORT", port, 1);
    pthread_t t;
    pthread_create(&t, NULL, stand_in_main, NULL);
    return t;
}

//// the host

static const void *host_extension(const clap_host_t *h, const char *id) {
    (void)h;
    (void)id;
    return NULL;
}
static void host_nothing(const clap_host_t *h) {
    (void)h;
}
static const clap_host_t HOST = {
    .clap_version = CLAP_VERSION_INIT,
    .name = "daw_plugin_test",
    .vendor = "zyxdrasil",
    .url = "",
    .version = "1",
    .get_extension = host_extension,
    .request_restart = host_nothing,
    .request_process = host_nothing,
    .request_callback = host_nothing,
};

// events in: one MIDI note-on, or nothing
static const clap_event_midi_t *note_now;
static uint32_t events_size(const clap_input_events_t *l) {
    (void)l;
    return note_now != NULL ? 1 : 0;
}
static const clap_event_header_t *events_get(const clap_input_events_t *l, uint32_t i) {
    (void)l;
    (void)i;
    return &note_now->header;
}
static const clap_input_events_t EVENTS_IN = {.size = events_size, .get = events_get};
static bool events_push(const clap_output_events_t *l, const clap_event_header_t *e) {
    (void)l;
    (void)e;
    return true;
}
static const clap_output_events_t EVENTS_OUT = {.try_push = events_push};

static double seconds_now(void) {
    struct timespec steady;
    clock_gettime(CLOCK_MONOTONIC, &steady);
    return (double)steady.tv_sec + steady.tv_nsec * 1e-9;
}

typedef struct {
    const clap_plugin_t *plugin;
    float in[2][FRAMES], out[2][FRAMES];
    long played; // frames so far
    double next; // when the next buffer is due
} daw_t;

// one buffer, on time: the tone in, `out` back
static void play(daw_t *d, const clap_event_midi_t *note) {
    for (int i = 0; i < FRAMES; i++) {
        d->in[0][i] = d->in[1][i] = (float)(0.4 * sin(2 * M_PI * TONE * (double)(d->played + i) / RATE));
    }
    float *in[2] = {d->in[0], d->in[1]}, *out[2] = {d->out[0], d->out[1]};
    clap_audio_buffer_t ins = {.data32 = in, .channel_count = 2}, outs = {.data32 = out, .channel_count = 2};
    clap_process_t p = {
        .steady_time = d->played,
        .frames_count = FRAMES,
        .audio_inputs = &ins,
        .audio_outputs = &outs,
        .audio_inputs_count = 1,
        .audio_outputs_count = 1,
        .in_events = &EVENTS_IN,
        .out_events = &EVENTS_OUT,
    };
    note_now = note;
    d->plugin->process(d->plugin, &p);
    note_now = NULL;
    d->played += FRAMES;
    d->next += (double)FRAMES / RATE;
    double wait = d->next - seconds_now();
    if (wait > 0) {
        usleep((useconds_t)(wait * 1e6));
    }
}

// what the tone in was, `late` frames ago, at sample i of the buffer just played
static double tone_was(const daw_t *d, int i, long late) {
    long at = d->played - FRAMES + i - late;
    return 0.4 * sin(2 * M_PI * TONE * (double)at / RATE);
}

static double largest_difference(const daw_t *d, double scale, long late) {
    double most = 0;
    for (int i = 0; i < FRAMES; i++) {
        double off = fabs(d->out[0][i] - scale * tone_was(d, i, late));
        if (off > most) {
            most = off;
        }
    }
    return most;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: daw_plugin_test <Zyxdrasil.clap> [--live seconds]\n");
        return 2;
    }
    double live = argc >= 4 && strcmp(argv[2], "--live") == 0 ? atof(argv[3]) : 0;
    pthread_t stand_in_thread = 0;
    if (live == 0) {
        stand_in_thread = stand_in_start();
    }

    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    const clap_plugin_entry_t *entry = lib != NULL ? dlsym(lib, "clap_entry") : NULL;
    if (entry == NULL || !entry->init(argv[1])) {
        printf("FAIL no CLAP plugin in %s\n", argv[1]);
        return 1;
    }
    const clap_plugin_factory_t *factory = entry->get_factory(CLAP_PLUGIN_FACTORY_ID);
    const clap_plugin_descriptor_t *about = factory->get_plugin_descriptor(factory, 0);
    check(factory->get_plugin_count(factory) == 1 && strcmp(about->id, "zyxdrasil.norns-plugin") == 0 &&
               strcmp(about->name, "Zyxdrasil") == 0,
           "one plugin, Zyxdrasil, with the id the earlier app's had");
    daw_t d = {.plugin = factory->create_plugin(factory, &HOST, about->id)};
    if (d.plugin == NULL || !d.plugin->init(d.plugin)) {
        printf("FAIL the plugin doesn't start\n");
        return 1;
    }
    d.plugin->activate(d.plugin, RATE, FRAMES, FRAMES);
    d.plugin->start_processing(d.plugin);
    const clap_plugin_latency_t *latency = d.plugin->get_extension(d.plugin, CLAP_EXT_LATENCY);
    long late = latency != NULL ? (long)latency->get(d.plugin) : -1;
    char what[160];
    snprintf(what, sizeof what, "latency: a buffer and two datagrams (%ld frames)", late);
    check(late == FRAMES + 2 * DAWLINK_FRAMES, what);
    d.next = seconds_now();
    clap_event_midi_t note = {
        .header = {.size = sizeof note, .space_id = CLAP_CORE_EVENT_SPACE_ID, .type = CLAP_EVENT_MIDI},
        .data = {0x90, 60, 100},
    };

    if (live > 0) {
        // against Zyxdrasil: what comes back, a second at a time
        long buffers = (long)(live * RATE / FRAMES);
        double sum = 0;
        long n = 0;
        for (long b = 0; b < buffers; b++) {
            play(&d, b == RATE / FRAMES ? &note : NULL);
            for (int i = 0; i < FRAMES; i++) {
                sum += d.out[0][i] * d.out[0][i];
            }
            n += FRAMES;
            if (n >= RATE) {
                printf("live: %.0f s: level back %.4f\n", (double)d.played / RATE, sqrt(sum / n));
                sum = 0;
                n = 0;
            }
        }
    } else {
        // nobody answers: the track passes through as it is
        atomic_store(&stand_in.answering, false);
        double most = 0;
        for (int b = 0; b < 20; b++) {
            play(&d, NULL);
            double off = largest_difference(&d, 1.0, 0);
            most = off > most ? off : most;
        }
        snprintf(what, sizeof what, "nobody answers: the track passes through (off by %g)", most);
        check(most < 1e-6, what); // a float tone against a double one

        // the stand-in answers: its sound (the tone at half), the latency late
        atomic_store(&stand_in.answering, true);
        for (int b = 0; b < 20; b++) {
            play(&d, b == 5 ? &note : NULL);
        }
        most = 0;
        for (int b = 0; b < 100; b++) {
            play(&d, NULL);
            double off = largest_difference(&d, 0.5, late);
            most = off > most ? off : most;
        }
        snprintf(what, sizeof what, "the answer comes back exactly the latency late (off by %g, %ld blocks)", most,
                 atomic_load(&stand_in.blocks));
        check(most < 1e-6, what);
        check(atomic_load(&stand_in.notes_on) == 1, "the note arrives, once");

        // the answers end: after half a second, the track passes through again
        atomic_store(&stand_in.answering, false);
        for (int b = 0; b < 60; b++) {
            play(&d, NULL);
        }
        snprintf(what, sizeof what, "the answers end: the track passes through again (off by %g)",
                 largest_difference(&d, 1.0, 0));
        check(largest_difference(&d, 1.0, 0) < 1e-6, what);
    }

    d.plugin->stop_processing(d.plugin);
    d.plugin->deactivate(d.plugin);
    if (live == 0) {
        usleep(200000);
        check(atomic_load(&stand_in.stops) == 1, "the DAW stops: the bridge is told, once");
        atomic_store(&stand_in.quit, true);
        pthread_join(stand_in_thread, NULL);
    }
    d.plugin->destroy(d.plugin);
    entry->deinit();
    dlclose(lib);
    if (fails == 0 && live == 0) {
        printf("the DAW plugin: all right\n");
    }
    return fails == 0 ? 0 : 1;
}
