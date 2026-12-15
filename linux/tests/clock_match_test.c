// src/bridge/clock_match.c on made-up clocks: a DAW playing in bursts of its buffer, as
// datagrams of DAWLINK_FRAMES, against JACK's periods, with the DAW's clock some ppm off.
// A tone goes each way; after the start both must arrive whole (no gaps, no jumps, the
// right pitch), with the rings neither running empty nor piling up.
//
//   cc -std=gnu11 -O2 -I src/bridge linux/tests/clock_match_test.c src/bridge/clock_match.c
//      $(pkg-config --cflags --libs samplerate) -lm

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "clock_match.h"
#include "daw_link.h"

#define SECONDS 90
#define SETTLE 15 // seconds before anything is judged

static int fails;

static void expect(const char *what, int ok, const char *detail) {
    if (!ok) {
        fails++;
        printf("FAIL %s (%s)\n", what, detail);
    }
}

// a tone as it arrives: zero crossings counted, and the largest step between two samples
typedef struct {
    double previous;
    long upward;
    double biggest_step;
    long quiet_runs; // samples that were silence after the start (a gap)
    int started;
} heard_t;

static void hear(heard_t *h, double v) {
    if (!h->started) {
        h->started = 1;
        h->previous = v;
    }
    double step = fabs(v - h->previous);
    if (step > h->biggest_step) {
        h->biggest_step = step;
    }
    if (h->previous < 0 && v >= 0) {
        h->upward++;
    }
    if (v == 0.0) {
        h->quiet_runs++;
    }
    h->previous = v;
}

typedef struct {
    unsigned daw_rate, daw_buffer;
    double daw_ppm; // how fast the DAW's clock runs against the true one
    unsigned jack_rate, period;
    double late; // each call comes up to this late (s), at random: the computer is busy
} trial_t;

// a call's time: when it is due, and up to `late` after
static double called(double due, double late) {
    return due + late * ((double)rand() / RAND_MAX);
}

static void run(const trial_t *t) {
    char name[160];
    snprintf(name, sizeof name, "DAW %u Hz / %u, %+.0f ppm; JACK %u Hz / %u; late up to %.1f ms", t->daw_rate,
             t->daw_buffer, t->daw_ppm, t->jack_rate, t->period, t->late * 1e3);
    clock_match_t *m = clock_match_new(t->daw_rate, t->jack_rate, t->period);
    if (m == NULL) {
        expect(name, 0, "no match made");
        return;
    }
    const double daw_tone = 440.0, jack_tone = 1000.0, amp = 0.5;
    // the true time between two of each side's calls
    double daw_every = t->daw_buffer / (t->daw_rate * (1.0 + t->daw_ppm * 1e-6));
    double jack_every = (double)t->period / t->jack_rate;
    double daw_next = 0.003, jack_next = 0.0; // they don't start together
    long daw_n = 0, jack_n = 0;

    float in[DAWLINK_FRAMES * 2], out[DAWLINK_FRAMES * 2];
    float *to[2], *from[2];
    for (int c = 0; c < 2; c++) {
        to[c] = malloc(t->period * sizeof(float));
        from[c] = malloc(t->period * sizeof(float));
    }
    heard_t at_daw = {0}, at_norns = {0};
    long daw_heard = 0, norns_heard = 0;
    long back_settled = 0, toward_settled = 0;
    long most_held = 0;
    int settled = 0;
    srand(1);

    while (daw_next < SECONDS || jack_next < SECONDS) {
        if (!settled && daw_next >= SETTLE && jack_next >= SETTLE) {
            settled = 1;
            clock_match_empties(m, &back_settled, &toward_settled);
        }
        if (daw_next <= jack_next) {
            // the DAW's buffer, sent as datagrams one after the other
            double now = called(daw_next, t->late);
            for (unsigned b = 0; b < t->daw_buffer / DAWLINK_FRAMES; b++) {
                for (int i = 0; i < DAWLINK_FRAMES; i++) {
                    double v = amp * sin(2 * M_PI * daw_tone * (double)daw_n++ / t->daw_rate);
                    in[i * 2] = in[i * 2 + 1] = (float)v;
                }
                clock_match_daw(m, in, out, DAWLINK_FRAMES, now + b * 2e-6);
                if (settled) {
                    for (int i = 0; i < DAWLINK_FRAMES; i++) {
                        hear(&at_daw, out[i * 2]);
                    }
                    daw_heard += DAWLINK_FRAMES;
                    long held = clock_match_held(m);
                    if (held > most_held) {
                        most_held = held;
                    }
                }
            }
            daw_next += daw_every;
        } else {
            for (unsigned i = 0; i < t->period; i++) {
                double v = amp * sin(2 * M_PI * jack_tone * (double)jack_n++ / t->jack_rate);
                from[0][i] = from[1][i] = (float)v;
            }
            clock_match_jack(m, to, (const float *const *)from, (int)t->period, called(jack_next, t->late / 4));
            if (settled) {
                for (unsigned i = 0; i < t->period; i++) {
                    hear(&at_norns, to[0][i]);
                }
                norns_heard += t->period;
            }
            jack_next += jack_every;
        }
    }

    char detail[400];
    long back, toward;
    clock_match_empties(m, &back, &toward);
    expect("no ring ran empty while starting", back_settled + toward_settled == 0, name);
    snprintf(detail, sizeof detail, "%s: %ld back, %ld toward after the start", name, back - back_settled,
             toward - toward_settled);
    expect("no ring ran empty", back == back_settled && toward == toward_settled, detail);

    // the DAW's clock runs fast: JACK's runs slow against it, by as much
    double ppm = clock_match_ppm(m), want = -t->daw_ppm;
    snprintf(detail, sizeof detail, "%s: steered %+.1f ppm, the clocks are %+.1f apart", name, ppm, want);
    // (late calls make the measure rougher: the sound stays whole, the figure wanders more)
    expect("steered to the clocks' difference", fabs(ppm - want) < 25 + 30e3 * t->late, detail);

    // the tones: the right pitch at the other side, measured in that side's samples
    double daw_seconds = (double)daw_heard / t->daw_rate;        // by the DAW's clock
    double norns_seconds = (double)norns_heard / t->jack_rate;   // by JACK's
    double jack_per_daw = 1.0 / (1.0 + t->daw_ppm * 1e-6);       // true seconds per DAW second
    double back_pitch = at_daw.upward / daw_seconds;
    double toward_pitch = at_norns.upward / norns_seconds;
    double back_want = jack_tone * jack_per_daw, toward_want = daw_tone / jack_per_daw;
    snprintf(detail, sizeof detail, "%s: %.3f Hz back (%.3f), %.3f Hz toward (%.3f)", name, back_pitch, back_want,
             toward_pitch, toward_want);
    expect("the tones keep their pitch", fabs(back_pitch / back_want - 1) < 2e-4 && fabs(toward_pitch / toward_want - 1) < 2e-4,
           detail);

    // whole: no step bigger than the tone itself takes between two samples, and no silence
    double back_step = 2 * M_PI * jack_tone * amp / t->daw_rate * 1.05;
    double toward_step = 2 * M_PI * daw_tone * amp / t->jack_rate * 1.05;
    snprintf(detail, sizeof detail, "%s: steps %.4f (most %.4f) and %.4f (most %.4f), %ld and %ld silent", name,
             at_daw.biggest_step, back_step, at_norns.biggest_step, toward_step, at_daw.quiet_runs,
             at_norns.quiet_runs);
    expect("the tones arrive whole", at_daw.biggest_step <= back_step && at_norns.biggest_step <= toward_step &&
                                         at_daw.quiet_runs == 0 && at_norns.quiet_runs == 0,
           detail);

    // and not held back more than a JACK period, the DAW's buffer and a little over
    long limit = (long)t->period + (long)(t->daw_buffer * (double)t->jack_rate / t->daw_rate) + 512;
    snprintf(detail, sizeof detail, "%s: held up to %ld frames (most %ld)", name, most_held, limit);
    expect("holds back little", most_held <= limit, detail);

    printf("%s: %+.1f ppm, held up to %ld frames, empty while starting: %ld back, %ld toward\n", name, ppm,
           most_held, back_settled, toward_settled);
    for (int c = 0; c < 2; c++) {
        free(to[c]);
        free(from[c]);
    }
    clock_match_free(m);
}

int main(void) {
    const trial_t trials[] = {
        {44100, 512, +150, 48000, 256, 0},
        {48000, 128, -80, 48000, 1024, 0},
        {48000, 1024, 0, 48000, 64, 0},
        {96000, 256, +300, 48000, 512, 0},
        {48000, 64, -40, 44100, 128, 0},
        {44100, 512, +150, 48000, 256, 0.002},
        {48000, 256, -100, 48000, 128, 0.001},
        {48000, 2048, +50, 48000, 1024, 0.003},
    };
    for (size_t i = 0; i < sizeof trials / sizeof trials[0]; i++) {
        run(&trials[i]);
    }
    expect("a match for impossible rates is refused", clock_match_new(0, 48000, 256) == NULL, "");
    if (fails == 0) {
        printf("clock match: all right\n");
    }
    return fails == 0 ? 0 : 1;
}
