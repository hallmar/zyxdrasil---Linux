// daw_bridge: Zyxdrasil's side of the DAW plugin (src/plugin). linux/zyxdrasil.sh starts it
// next to norns; it waits until a DAW plays the plugin.
//
// - UDP on 127.0.0.1, port DAWLINK_PORT (src/bridge/daw_link.h; ZYXDRASIL_DAW_PORT for the
//   tests): the track's sound and MIDI come in, Zyxdrasil's sound goes back. One DAW at a
//   time: while one plays, datagrams from anywhere else get no answer (that plugin then
//   passes its track's sound through, as without Zyxdrasil).
// - JACK client "zyxdrasil-daw", with ports only while a DAW plays: out_1, out_2 (the
//   track's sound) and in_1, in_2 (Zyxdrasil's). The input router in norns
//   (src/audio/input_router.c) sees them come and links them: norns' input hears the DAW
//   instead of the INPUT switch's choice, and norns' output plays into the DAW instead of
//   the speakers. When the DAW stops (it says so, or a second goes by without a word) the
//   ports go and all is as it was.
// - the two clocks: src/bridge/clock_match.c.
// - ALSA sequencer client "Zyxdrasil DAW", port "DAW": the track's MIDI, played into norns'
//   "virtual" device (src/shared/norns_midi.h).

#include <alsa/asoundlib.h>
#include <arpa/inet.h>
#include <errno.h>
#include <jack/jack.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include "clock_match.h"
#include "daw_link.h"
#include "norns_midi.h"

#define NAME "daw_bridge"
#define QUIET_S 1.0         // this long without a word from the DAW: it stopped
#define LINK_EVERY_S 2.0    // how often the MIDI link to norns is looked after
#define REPORT_EVERY_S 60.0 // and the clocks reported in the log

static double steady_seconds(void) {
    struct timespec steady;
    clock_gettime(CLOCK_MONOTONIC, &steady);
    return (double)steady.tv_sec + steady.tv_nsec * 1e-9;
}

static volatile sig_atomic_t quitting;

static void on_signal(int sig) {
    (void)sig;
    quitting = 1;
}

//// one DAW playing

typedef struct {
    struct sockaddr_in from; // its plugin's address
    unsigned rate;
    unsigned period;         // JACK's buffer size it began with
    clock_match_t *match;
    jack_port_t *out[2], *in[2];
    double heard_at;         // when it last said something
    double reported_at;
} session_t;

static jack_client_t *jack;
static _Atomic(session_t *) playing;  // what the JACK callback works with (NULL: nothing)
static atomic_ulong cycles;           // JACK's process calls so far
static atomic_bool period_changed;

static int process(jack_nframes_t frames, void *arg) {
    (void)arg;
    session_t *s = atomic_load(&playing);
    if (s != NULL) {
        float *to_norns[2], *from_norns[2];
        for (int c = 0; c < 2; c++) {
            to_norns[c] = jack_port_get_buffer(s->out[c], frames);
            from_norns[c] = jack_port_get_buffer(s->in[c], frames);
        }
        clock_match_jack(s->match, to_norns, (const float *const *)from_norns, (int)frames, steady_seconds());
    }
    atomic_fetch_add(&cycles, 1);
    return 0;
}

static int on_period(jack_nframes_t frames, void *arg) {
    (void)frames;
    (void)arg;
    atomic_store(&period_changed, true);
    return 0;
}

static void jack_went(void *arg) {
    (void)arg;
    quitting = 1;
}

static const char *who(const struct sockaddr_in *a) {
    static char text[64];
    char ip[INET_ADDRSTRLEN];
    inet_ntop(AF_INET, &a->sin_addr, ip, sizeof ip);
    snprintf(text, sizeof text, "%s:%u", ip, ntohs(a->sin_port));
    return text;
}

static session_t *begin(const struct sockaddr_in *from, unsigned rate) {
    session_t *s = calloc(1, sizeof *s);
    if (s == NULL) {
        return NULL;
    }
    s->from = *from;
    s->rate = rate;
    s->period = jack_get_buffer_size(jack);
    s->match = clock_match_new(rate, jack_get_sample_rate(jack), s->period);
    static const char *const out_names[2] = {"out_1", "out_2"}, *const in_names[2] = {"in_1", "in_2"};
    bool ports = true;
    for (int c = 0; c < 2; c++) {
        s->out[c] = jack_port_register(jack, out_names[c], JACK_DEFAULT_AUDIO_TYPE, JackPortIsOutput, 0);
        s->in[c] = jack_port_register(jack, in_names[c], JACK_DEFAULT_AUDIO_TYPE, JackPortIsInput, 0);
        ports = ports && s->out[c] != NULL && s->in[c] != NULL;
    }
    if (s->match == NULL || !ports) {
        fprintf(stderr, NAME ": can't play the DAW at %u Hz\n", rate);
        for (int c = 0; c < 2; c++) {
            if (s->out[c] != NULL) {
                jack_port_unregister(jack, s->out[c]);
            }
            if (s->in[c] != NULL) {
                jack_port_unregister(jack, s->in[c]);
            }
        }
        clock_match_free(s->match);
        free(s);
        return NULL;
    }
    s->heard_at = s->reported_at = steady_seconds();
    atomic_store(&playing, s);
    fprintf(stderr, NAME ": a DAW plays (%u Hz, from %s); Zyxdrasil's sound goes to it\n", rate, who(from));
    return s;
}

static void report(session_t *s) {
    long back, toward;
    clock_match_empties(s->match, &back, &toward);
    fprintf(stderr, NAME ": the clocks: %+.1f ppm apart; %ld and %ld times short\n", clock_match_ppm(s->match), back,
            toward);
    s->reported_at = steady_seconds();
}

static void end(session_t *s, const char *why) {
    atomic_store(&playing, NULL);
    // the JACK callback may be working with it still: let two calls go by (or a moment, if
    // JACK has stopped calling)
    unsigned long seen = atomic_load(&cycles);
    for (int i = 0; i < 500 && atomic_load(&cycles) < seen + 2; i++) {
        usleep(1000);
    }
    report(s);
    for (int c = 0; c < 2; c++) {
        jack_port_unregister(jack, s->out[c]);
        jack_port_unregister(jack, s->in[c]);
    }
    clock_match_free(s->match);
    fprintf(stderr, NAME ": the DAW %s; Zyxdrasil's sound back as it was\n", why);
    free(s);
}

static bool same_sender(const struct sockaddr_in *a, const struct sockaddr_in *b) {
    return a->sin_addr.s_addr == b->sin_addr.s_addr && a->sin_port == b->sin_port;
}

//// MIDI into norns

static snd_seq_t *seq;
static int seq_port = -1;
static snd_midi_event_t *encoder;

static void midi_open(void) {
    if (snd_seq_open(&seq, "default", SND_SEQ_OPEN_OUTPUT, SND_SEQ_NONBLOCK) < 0) {
        seq = NULL;
        fprintf(stderr, NAME ": no ALSA sequencer: the DAW's MIDI doesn't reach Zyxdrasil\n");
        return;
    }
    snd_seq_set_client_name(seq, "Zyxdrasil DAW");
    seq_port = snd_seq_create_simple_port(seq, "DAW", SND_SEQ_PORT_CAP_READ | SND_SEQ_PORT_CAP_SUBS_READ,
                                          SND_SEQ_PORT_TYPE_MIDI_GENERIC | SND_SEQ_PORT_TYPE_APPLICATION);
    if (seq_port < 0 || snd_midi_event_new(DAWLINK_MIDI_MOST, &encoder) < 0) {
        fprintf(stderr, NAME ": no sequencer port: the DAW's MIDI doesn't reach Zyxdrasil\n");
        snd_seq_close(seq);
        seq = NULL;
    }
}

static void midi_link(void) {
    int c, p;
    if (seq != NULL && norns_midi_link(seq, seq_port, false, &c, &p)) {
        fprintf(stderr, NAME ": the DAW's MIDI goes to Zyxdrasil's \"virtual\" (sequencer %d:%d)\n", c, p);
    }
}

static void midi_play(const uint8_t *bytes, int n) {
    if (seq == NULL) {
        return;
    }
    snd_midi_event_reset_encode(encoder);
    for (int i = 0; i < n; i++) {
        snd_seq_event_t ev;
        snd_seq_ev_clear(&ev);
        if (snd_midi_event_encode_byte(encoder, bytes[i], &ev) != 1) {
            continue; // the message isn't whole yet
        }
        snd_seq_ev_set_source(&ev, seq_port);
        snd_seq_ev_set_subs(&ev);
        snd_seq_ev_set_direct(&ev);
        snd_seq_event_output_direct(seq, &ev);
    }
}

//// the network

static int open_socket(void) {
    const char *asked = getenv("ZYXDRASIL_DAW_PORT");
    int port = asked != NULL ? atoi(asked) : DAWLINK_PORT;
    int fd = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    struct sockaddr_in here = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
    here.sin_addr.s_addr = htonl(INADDR_LOOPBACK); // this computer only
    if (fd < 0 || bind(fd, (struct sockaddr *)&here, sizeof here) != 0) {
        fprintf(stderr, NAME ": can't listen on 127.0.0.1:%d (%s)\n", port, strerror(errno));
        if (fd >= 0) {
            close(fd);
        }
        return -1;
    }
    fprintf(stderr, NAME ": waiting for a DAW on 127.0.0.1:%d\n", port);
    return fd;
}

int main(void) {
    struct sigaction quit = {.sa_handler = on_signal};
    sigaction(SIGTERM, &quit, NULL);
    sigaction(SIGINT, &quit, NULL);
    signal(SIGPIPE, SIG_IGN);

    jack = jack_client_open("zyxdrasil-daw", JackNoStartServer, NULL);
    if (jack == NULL) {
        fprintf(stderr, NAME ": no JACK (PipeWire): nothing to do\n");
        return 1;
    }
    jack_set_process_callback(jack, process, NULL);
    jack_set_buffer_size_callback(jack, on_period, NULL);
    jack_on_shutdown(jack, jack_went, NULL);
    if (jack_activate(jack) != 0) {
        fprintf(stderr, NAME ": JACK won't start the client\n");
        return 1;
    }
    int fd = open_socket();
    if (fd < 0) {
        return 1;
    }
    midi_open();
    midi_link();

    static uint8_t datagram[DAWLINK_MOST_BYTES + 1];
    static float in[DAWLINK_FRAMES * 2], out[DAWLINK_FRAMES * 2];
    static uint8_t answer[DAWLINK_SOUND_BYTES];
    session_t *s = NULL;
    double linked_at = steady_seconds();
    bool told_busy = false;

    while (!quitting) {
        struct pollfd wait = {.fd = fd, .events = POLLIN};
        int ready = poll(&wait, 1, 250);
        double now = steady_seconds();
        if (now - linked_at >= LINK_EVERY_S) {
            midi_link();
            linked_at = now;
        }
        // (JACK calls this as a client starts, too: only a size that changed counts)
        if (atomic_exchange(&period_changed, false) && s != NULL && jack_get_buffer_size(jack) != s->period) {
            end(s, "goes on with JACK's new buffer size");
            s = NULL;
        }
        if (s != NULL && now - s->heard_at > QUIET_S) {
            end(s, "went quiet");
            s = NULL;
        }
        if (s != NULL && now - s->reported_at > REPORT_EVERY_S) {
            report(s);
        }
        if (ready <= 0) {
            continue;
        }

        struct sockaddr_in sender;
        socklen_t sender_size = sizeof sender;
        ssize_t got = recvfrom(fd, datagram, sizeof datagram, 0, (struct sockaddr *)&sender, &sender_size);
        dawlink_head_t head;
        if (got < (ssize_t)sizeof head) {
            continue;
        }
        memcpy(&head, datagram, sizeof head);
        if (dawlink_check(&head, (long)got) != 0) {
            continue;
        }
        if (s != NULL && !same_sender(&sender, &s->from)) {
            if (!told_busy) {
                fprintf(stderr, NAME ": a second DAW plugin (%s) gets no answer while one plays\n", who(&sender));
                told_busy = true;
            }
            continue;
        }

        switch (head.what) {
        case DAWLINK_MIDI:
            midi_play(datagram + sizeof head, head.count);
            if (s != NULL) {
                s->heard_at = now;
            }
            break;
        case DAWLINK_STOP:
            if (s != NULL) {
                end(s, "stopped");
                s = NULL;
                told_busy = false;
            }
            break;
        case DAWLINK_SOUND:
            if (s != NULL && head.rate != s->rate) {
                end(s, "changed its sample rate");
                s = NULL;
            }
            if (s == NULL) {
                s = begin(&sender, head.rate);
                told_busy = false;
                if (s == NULL) {
                    break;
                }
            }
            s->heard_at = now;
            memcpy(in, datagram + sizeof head, sizeof in);
            clock_match_daw(s->match, in, out, DAWLINK_FRAMES, now);
            memcpy(answer, &head, sizeof head);
            memcpy(answer + sizeof head, out, sizeof out);
            sendto(fd, answer, sizeof answer, 0, (struct sockaddr *)&s->from, sizeof s->from);
            break;
        }
    }

    if (s != NULL) {
        end(s, "is left (Zyxdrasil quits)");
    }
    close(fd);
    jack_client_close(jack);
    if (seq != NULL) {
        snd_midi_event_free(encoder);
        snd_seq_close(seq);
    }
    return 0;
}
