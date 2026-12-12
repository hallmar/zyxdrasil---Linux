/*
 * nb_adapter_test.c: the plugin bridge's clock adapter (linux/nb_adapter.h), offline.
 *
 * a DAW and jack run side by side on two clocks that do not agree: the DAW sends blocks of
 * a sine at its rate, jack's process cycles pull them at jack's rate and push a sine back.
 * after priming no cycle on either side may go silent, the drift correction has to settle
 * on the clocks' real ratio, and the sines have to arrive at their pitch.
 *
 *   cc -std=c11 -O2 -I linux linux/tests/nb_adapter_test.c linux/nb_adapter.c \
 *      $(pkg-config --cflags --libs samplerate) -lm -o /tmp/nbt && /tmp/nbt
 */

#define _DEFAULT_SOURCE // M_PI
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "nb_adapter.h"

#define BLOCK 128

static int failures = 0;

static void check(int ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) {
        failures++;
    }
}

// frequency of a signal from its upward zero crossings
typedef struct {
    double last;
    long n, first, last_cross, crossings;
} pitch_t;

static void pitch_add(pitch_t *p, double v) {
    if (p->last < 0 && v >= 0) {
        if (p->crossings == 0) {
            p->first = p->n;
        }
        p->last_cross = p->n;
        p->crossings++;
    }
    p->last = v;
    p->n++;
}

static double pitch_hz(const pitch_t *p, double rate) {
    return p->crossings < 2 ? 0 : (p->crossings - 1) * rate / (p->last_cross - p->first);
}

static int run(unsigned host_rate, unsigned jack_rate, unsigned period, double ppm) {
    printf("-- daw %u Hz, jack %u Hz period %u, daw clock %+.0f ppm\n", host_rate, jack_rate, period, ppm);
    nb_adapter_t *a = nb_adapter_create(2, BLOCK, host_rate, period, jack_rate);
    if (a == NULL) {
        check(0, "adapter created");
        return 1;
    }
    const double seconds = 120, warmup = 20;
    const double f_daw = 440, f_norns = 330;
    // real times of the next DAW block and the next jack cycle
    double host_dt = BLOCK / (host_rate * (1 + ppm * 1e-6));
    double jack_dt = (double)period / jack_rate;
    double t_host = 0, t_jack = 0.0003;
    long host_n = 0, jack_n = 0;
    float in[2][BLOCK], out[2][BLOCK];
    float *inp[2] = {in[0], in[1]}, *outp[2] = {out[0], out[1]};
    float *to[2], *from[2];
    for (int c = 0; c < 2; c++) {
        to[c] = calloc(period, sizeof(float));
        from[c] = calloc(period, sizeof(float));
    }
    long host_silent = 0, jack_silent = 0;
    pitch_t at_jack = {0}, at_daw = {0};
    double corr_sum = 0;
    long corr_n = 0;

    while (t_host < seconds || t_jack < seconds) {
        int warm = (t_host < t_jack ? t_host : t_jack) > warmup;
        if (t_host <= t_jack) {
            for (int i = 0; i < BLOCK; i++, host_n++) {
                in[0][i] = in[1][i] = (float)sin(2 * M_PI * f_daw * host_n / host_rate);
            }
            int r = nb_adapter_push_and_pull(a, inp, outp, BLOCK);
            if (warm) {
                host_silent += r != 0;
                for (int i = 0; i < BLOCK; i++) {
                    pitch_add(&at_daw, out[0][i]);
                }
            }
            t_host += host_dt;
        } else {
            for (unsigned i = 0; i < period; i++, jack_n++) {
                from[0][i] = from[1][i] = (float)sin(2 * M_PI * f_norns * jack_n / jack_rate);
            }
            int r = nb_adapter_pull_and_push(a, to, from, period);
            if (warm) {
                jack_silent += r != 0;
                for (unsigned i = 0; i < period; i++) {
                    pitch_add(&at_jack, to[0][i]);
                }
                corr_sum += nb_adapter_correction(a);
                corr_n++;
            }
            t_jack += jack_dt;
        }
    }
    int before = failures;
    check(host_silent == 0, "the DAW gets norns' audio in every block");
    check(jack_silent == 0, "norns gets the DAW's audio in every cycle");
    // a DAW clock fast by ppm: it brings (1 + ppm) DAW frames per nominal frame
    double corr = corr_sum / corr_n;
    printf("     correction %.6f (clocks %.6f)\n", corr, 1 + ppm * 1e-6);
    check(fabs(corr - (1 + ppm * 1e-6)) < 50e-6, "the correction settles on the clocks' ratio");
    // pitches back on the clock that made them: the DAW's sine, made on a clock fast by
    // ppm, is that much higher on jack's; norns' sine is that much lower on the DAW's
    double hz_jack = pitch_hz(&at_jack, jack_rate) / (1 + ppm * 1e-6);
    double hz_daw = pitch_hz(&at_daw, host_rate) * (1 + ppm * 1e-6);
    printf("     440 Hz at jack: %.3f Hz, 330 Hz at the DAW: %.3f Hz\n", hz_jack, hz_daw);
    check(fabs(hz_jack - f_daw) < 0.05, "the DAW's sine reaches norns at its pitch");
    check(fabs(hz_daw - f_norns) < 0.05, "norns' sine reaches the DAW at its pitch");
    for (int c = 0; c < 2; c++) {
        free(to[c]);
        free(from[c]);
    }
    nb_adapter_destroy(a);
    return failures != before;
}

int main(void) {
    run(48000, 48000, 256, 0);
    run(44100, 48000, 256, 300);
    run(96000, 48000, 128, -200);
    run(48000, 44100, 1024, 100);
    printf(failures ? "%d FAILED\n" : "all passed\n", failures);
    return failures != 0;
}
