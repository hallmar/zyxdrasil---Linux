/*
 * plugin_bridge.c
 *
 * the norns side of the plugin (linux/plugin: VST3, CLAP, LV2): a jack client that receives
 * the DAW's audio from the plugin over UDP (127.0.0.1, see bridge_protocol.h), resamples
 * between the DAW clock and the jack clock (linux/nb_adapter.h: PipeWire's jack library has
 * no adapter), and answers each block with norns' output. while a plugin is playing, crone's
 * inputs come from the DAW instead of the audio interface and crone's main output goes to the
 * DAW instead of the speakers; when it stops (bye or 1 s of silence) the original connections
 * come back. the DAW's MIDI goes out of the ALSA sequencer port "Skuld plugin:DAW", which
 * subscribes itself to norns' virtual MIDI port (matron's "virtual" device), so scripts see
 * it there.
 *
 * build/linux/plugin_bridge, started by linux/norns.sh; idle until a plugin connects. (it
 * began as the bridge of Verdandi's AUv3 on macOS.)
 */

#include <arpa/inet.h>
#include <errno.h>
#include <jack/jack.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include "bridge_protocol.h"

#include <alsa/asoundlib.h>

#include "../../matron/src/platform/linux/product.h"
#include "nb_adapter.h"
#define BRIDGE "plugin_bridge"
#define CLIENT_NAME "skuld-plugin"
#define PLUGIN "plugin"

#define IDLE_TIMEOUT_MS 1000
#define MAX_LINKS 16
#define PORT_NAME 320 // jack_port_name_size() on jack2 is 256 + client name

static jack_client_t *client;
static jack_port_t *to_crone[NB_CHANNELS];   // our outputs -> crone:input_N
static jack_port_t *from_crone[NB_CHANNELS]; // crone:output_N -> our inputs
static _Atomic(nb_adapter_t *) adapter = NULL;


// connections we replaced while active: src -> dst pairs
static char saved[MAX_LINKS][2][PORT_NAME];
static int n_saved = 0;

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static int process(jack_nframes_t nframes, void *arg) {
    (void)arg;
    float *to[NB_CHANNELS], *from[NB_CHANNELS];
    for (int c = 0; c < NB_CHANNELS; c++) {
        to[c] = (float *)jack_port_get_buffer(to_crone[c], nframes);
        from[c] = (float *)jack_port_get_buffer(from_crone[c], nframes);
    }
    nb_adapter_t *a = atomic_load(&adapter);
    if (a == NULL) {
        for (int c = 0; c < NB_CHANNELS; c++) {
            memset(to[c], 0, nframes * sizeof(float));
        }
        return 0;
    }
    // into the jack graph (to crone), out of it (from crone)
    nb_adapter_pull_and_push(a, to, from, nframes);
    return 0;
}

static void on_shutdown(void *arg) {
    (void)arg;
    exit(0);
}

static void save_and_disconnect(const char *src, const char *dst) {
    if (n_saved < MAX_LINKS && jack_disconnect(client, src, dst) == 0) {
        snprintf(saved[n_saved][0], PORT_NAME, "%s", src);
        snprintf(saved[n_saved][1], PORT_NAME, "%s", dst);
        n_saved++;
    }
}

// crone's main inputs and outputs: take them over from the audio interface
static void rewire_to_au(void) {
    char name[64];
    n_saved = 0;
    for (int c = 0; c < NB_CHANNELS; c++) {
        snprintf(name, sizeof(name), "crone:input_%d", c + 1);
        jack_port_t *in = jack_port_by_name(client, name);
        if (in != NULL) {
            const char **src = jack_port_get_all_connections(client, in);
            for (int i = 0; src != NULL && src[i] != NULL; i++) {
                save_and_disconnect(src[i], name);
            }
            jack_free(src);
            jack_connect(client, jack_port_name(to_crone[c]), name);
        }
        snprintf(name, sizeof(name), "crone:output_%d", c + 1);
        jack_port_t *out = jack_port_by_name(client, name);
        if (out != NULL) {
            const char **dst = jack_port_get_all_connections(client, out);
            for (int i = 0; dst != NULL && dst[i] != NULL; i++) {
                if (strncmp(dst[i], "system:", 7) == 0) {
                    save_and_disconnect(name, dst[i]);
                }
            }
            jack_free(dst);
            jack_connect(client, name, jack_port_name(from_crone[c]));
        }
    }
}

static void rewire_back(void) {
    for (int c = 0; c < NB_CHANNELS; c++) {
        char name[64];
        snprintf(name, sizeof(name), "crone:input_%d", c + 1);
        jack_disconnect(client, jack_port_name(to_crone[c]), name);
        snprintf(name, sizeof(name), "crone:output_%d", c + 1);
        jack_disconnect(client, name, jack_port_name(from_crone[c]));
    }
    for (int i = 0; i < n_saved; i++) {
        jack_connect(client, saved[i][0], saved[i][1]);
    }
    n_saved = 0;
}

static void activate(uint32_t sample_rate) {
    nb_adapter_t *a = nb_adapter_create(NB_CHANNELS, NB_BLOCK, sample_rate, jack_get_buffer_size(client),
                                        jack_get_sample_rate(client));
    if (a == NULL) {
        fprintf(stderr, BRIDGE ": cannot create adapter (%u Hz)\n", sample_rate);
        return;
    }
    atomic_store(&adapter, a);
    rewire_to_au();
    fprintf(stderr, BRIDGE ": " PLUGIN " connected (%u Hz), norns audio goes through the DAW\n", sample_rate);
}

static void deactivate(void) {
    nb_adapter_t *a = atomic_exchange(&adapter, NULL);
    if (a == NULL) {
        return;
    }
    rewire_back();
    // let a running process cycle finish with the old adapter
    usleep(100000);
    nb_adapter_destroy(a);
    fprintf(stderr, BRIDGE ": " PLUGIN " gone, norns audio back on the audio interface\n");
}


static snd_seq_t *seq = NULL;
static int seq_port = -1;
static snd_midi_event_t *seq_encoder = NULL;
static int norns_client = -1, norns_port = -1; // subscribed to, -1 if none
static double midi_checked = 0;

static void midi_open(void) {
    if (snd_seq_open(&seq, "default", SND_SEQ_OPEN_OUTPUT, SND_SEQ_NONBLOCK) < 0) {
        seq = NULL;
        fprintf(stderr, BRIDGE ": no ALSA sequencer, DAW MIDI will not reach norns\n");
        return;
    }
    snd_seq_set_client_name(seq, LINUX_PRODUCT " plugin");
    seq_port = snd_seq_create_simple_port(seq, "DAW", SND_SEQ_PORT_CAP_READ | SND_SEQ_PORT_CAP_SUBS_READ,
                                          SND_SEQ_PORT_TYPE_MIDI_GENERIC | SND_SEQ_PORT_TYPE_APPLICATION);
    if (seq_port < 0 || snd_midi_event_new(NB_MAX_MIDI, &seq_encoder) < 0) {
        fprintf(stderr, BRIDGE ": no ALSA sequencer port, DAW MIDI will not reach norns\n");
        snd_seq_close(seq);
        seq = NULL;
    }
}

// is this sequencer client one of norns' processes (matron)?
static int is_norns(int pid) {
    char path[64], comm[32] = "";
    snprintf(path, sizeof(path), "/proc/%d/comm", pid);
    FILE *f = fopen(path, "r");
    if (f == NULL) {
        return 0;
    }
    if (fgets(comm, sizeof(comm), f) == NULL) {
        comm[0] = '\0';
    }
    fclose(f);
    return strcmp(comm, "norns\n") == 0;
}

// matron's virtual MIDI device is an ALSA "virtual" rawmidi: a sequencer client of the norns
// process with one port, "Virtual RawMIDI". subscribe it to our port; again after norns
// restarts (its client is then a new one)
static void midi_check(void) {
    if (seq == NULL || now_ms() - midi_checked < 2000) {
        return;
    }
    midi_checked = now_ms();
    snd_seq_port_info_t *pi;
    snd_seq_port_info_alloca(&pi);
    if (norns_client >= 0 && snd_seq_get_any_port_info(seq, norns_client, norns_port, pi) == 0) {
        return;
    }
    norns_client = norns_port = -1;
    snd_seq_client_info_t *ci;
    snd_seq_client_info_alloca(&ci);
    snd_seq_client_info_set_client(ci, -1);
    while (snd_seq_query_next_client(seq, ci) >= 0) {
        int c = snd_seq_client_info_get_client(ci);
        if (!is_norns(snd_seq_client_info_get_pid(ci))) {
            continue;
        }
        snd_seq_port_info_set_client(pi, c);
        snd_seq_port_info_set_port(pi, -1);
        while (snd_seq_query_next_port(seq, pi) >= 0) {
            unsigned caps = snd_seq_port_info_get_capability(pi);
            if ((caps & (SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE)) !=
                (SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE)) {
                continue;
            }
            int p = snd_seq_port_info_get_port(pi);
            int r = snd_seq_connect_to(seq, seq_port, c, p);
            if (r == 0 || r == -EBUSY) {
                norns_client = c;
                norns_port = p;
                fprintf(stderr, BRIDGE ": DAW MIDI goes to norns (sequencer %d:%d)\n", c, p);
                return;
            }
        }
    }
}

static void midi_forward(const uint8_t *bytes, int n) {
    if (seq == NULL) {
        return;
    }
    midi_check();
    snd_midi_event_reset_encode(seq_encoder);
    for (int i = 0; i < n; i++) {
        snd_seq_event_t ev;
        snd_seq_ev_clear(&ev);
        if (snd_midi_event_encode_byte(seq_encoder, bytes[i], &ev) == 1) {
            snd_seq_ev_set_source(&ev, seq_port);
            snd_seq_ev_set_subs(&ev);
            snd_seq_ev_set_direct(&ev);
            snd_seq_event_output_direct(seq, &ev);
        }
    }
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    jack_status_t status;
    client = jack_client_open(CLIENT_NAME, JackNoStartServer, &status);
    if (client == NULL) {
        fprintf(stderr, BRIDGE ": no jack server\n");
        return 1;
    }
    for (int c = 0; c < NB_CHANNELS; c++) {
        char name[16];
        snprintf(name, sizeof(name), "out_%d", c + 1);
        to_crone[c] = jack_port_register(client, name, JACK_DEFAULT_AUDIO_TYPE, JackPortIsOutput, 0);
        snprintf(name, sizeof(name), "in_%d", c + 1);
        from_crone[c] = jack_port_register(client, name, JACK_DEFAULT_AUDIO_TYPE, JackPortIsInput, 0);
    }
    jack_set_process_callback(client, process, NULL);
    jack_on_shutdown(client, on_shutdown, NULL);
    if (jack_activate(client) != 0) {
        fprintf(stderr, BRIDGE ": cannot activate\n");
        return 1;
    }

    midi_open();

    int port = getenv("NORNS_AUV3_PORT") ? atoi(getenv("NORNS_AUV3_PORT")) : NB_PORT;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in addr = {0};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (sock < 0 || bind(sock, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        fprintf(stderr, BRIDGE ": cannot bind 127.0.0.1:%d (%s)\n", port, strerror(errno));
        return 1;
    }
    struct timeval tv = {0, 200000};
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    fprintf(stderr, BRIDGE ": waiting for the " PLUGIN " on 127.0.0.1:%d\n", port);

    uint8_t pkt[NB_MAX_PACKET];
    float in[NB_CHANNELS][NB_BLOCK], out[NB_CHANNELS][NB_BLOCK];
    float *inp[NB_CHANNELS], *outp[NB_CHANNELS];
    for (int c = 0; c < NB_CHANNELS; c++) {
        inp[c] = in[c];
        outp[c] = out[c];
    }
    uint32_t rate = 0;
    double last = 0;

    for (;;) {
        struct sockaddr_in from;
        socklen_t flen = sizeof(from);
        ssize_t n = recvfrom(sock, pkt, sizeof(pkt), 0, (struct sockaddr *)&from, &flen);
        midi_check();
        if (n < (ssize_t)sizeof(nb_header_t)) {
            if (atomic_load(&adapter) != NULL && now_ms() - last > IDLE_TIMEOUT_MS) {
                deactivate();
                rate = 0;
            }
            continue;
        }
        nb_header_t h;
        memcpy(&h, pkt, sizeof(h));
        if (h.magic != NB_MAGIC) {
            continue;
        }
        last = now_ms();
        if (h.type == NB_MIDI) {
            if (h.frames <= NB_MAX_MIDI && n >= (ssize_t)(sizeof(h) + h.frames)) {
                midi_forward(pkt + sizeof(h), h.frames);
            }
            continue;
        }
        if (h.type == NB_BYE) {
            deactivate();
            rate = 0;
            continue;
        }
        if (h.type != NB_AUDIO || h.frames != NB_BLOCK || n != (ssize_t)(sizeof(h) + NB_AUDIO_BYTES(NB_BLOCK))) {
            continue;
        }
        if (h.sample_rate != rate) {
            deactivate();
            rate = h.sample_rate;
            activate(rate);
        }
        nb_adapter_t *a = atomic_load(&adapter);
        for (int c = 0; c < NB_CHANNELS; c++) {
            memcpy(in[c], pkt + sizeof(h) + c * NB_BLOCK * sizeof(float), NB_BLOCK * sizeof(float));
        }
        if (a == NULL || nb_adapter_push_and_pull(a, inp, outp, NB_BLOCK) != 0) {
            memset(out, 0, sizeof(out));
        }
        // how far apart the DAW's and jack's clocks are, now and then
        static double stats = 0;
        if (a != NULL && last - stats > 10000) {
            stats = last;
            fprintf(stderr, BRIDGE ": clocks %+.0f ppm apart (jack period %u)\n",
                    (nb_adapter_correction(a) - 1) * 1e6, jack_get_buffer_size(client));
        }
        for (int c = 0; c < NB_CHANNELS; c++) {
            memcpy(pkt + sizeof(h) + c * NB_BLOCK * sizeof(float), out[c], NB_BLOCK * sizeof(float));
        }
        sendto(sock, pkt, sizeof(h) + NB_AUDIO_BYTES(NB_BLOCK), 0, (struct sockaddr *)&from, flen);
    }
}
