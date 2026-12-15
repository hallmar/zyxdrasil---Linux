/*
 * rack_host_test.c: the plugin host's core (src/rack/rack_host.c) with a test instrument
 * (rack_test_synth.c, built as <dir>/test.clap): it is found by a scan and Zyxdrasil's own
 * plugin is not, a MIDI note comes back as a sine at its pitch, a note off silences it, its
 * timer runs, and its state survives an unload and a load. linux/tests/run.sh builds both:
 *
 *   rack_host_test <dir with test.clap and Zyxdrasil.clap>
 */

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "rack_host.h"

static int wrong = 0;

// one claim about the host; only the ones that fail are printed
static void check(int ok, const char *what) {
    if (!ok) {
        printf("FAIL %s\n", what);
        wrong++;
    }
}

typedef struct {
    int found_test, found_self;
    char path[4096], id[256];
} scan_t;

static void found(void *ctx, const char *path, const char *id, const char *name, const char *vendor) {
    scan_t *s = ctx;
    (void)vendor;
    if (strcmp(name, "Test Synth") == 0) {
        s->found_test = 1;
        snprintf(s->path, sizeof s->path, "%s", path);
        snprintf(s->id, sizeof s->id, "%s", id);
    }
    if (strstr(path, "Zyxdrasil.clap") != NULL) s->found_self = 1;
}

// rms of n samples; and the pitch from zero crossings (rising)
static double rms(const float *x, int n) {
    double s = 0;
    for (int i = 0; i < n; i++) s += x[i] * x[i];
    return sqrt(s / n);
}
static double pitch(const float *x, int n, double rate) {
    int first = -1, last = -1, count = 0;
    for (int i = 1; i < n; i++) {
        if (x[i - 1] < 0 && x[i] >= 0) {
            if (first < 0) first = i;
            last = i;
            count++;
        }
    }
    return count > 1 ? (count - 1) * rate / (last - first) : 0;
}

#define RATE 48000
#define BLOCK 256
#define BLOCKS 40

static void render(rack_host_t *h, const rack_midi_t *m, int nm, float *l, float *r) {
    rack_on_audio_thread = true;
    for (int b = 0; b < BLOCKS; b++) {
        rack_host_process(h, BLOCK, b == 0 ? m : NULL, b == 0 ? nm : 0, l + b * BLOCK, r + b * BLOCK);
    }
    rack_on_audio_thread = false;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: rack_host_test <dir>\n");
        return 2;
    }
    const char *dirs[] = {argv[1]};
    scan_t s = {0};
    rack_scan(dirs, 1, "Zyxdrasil.clap", found, &s);
    check(s.found_test, "the scan finds the test synth");
    check(!s.found_self, "the scan leaves out Zyxdrasil's own plugin");

    char err[512] = "";
    rack_host_t *h = rack_host_load(s.path, s.id, RATE, 1024, NULL, err, sizeof err);
    check(h != NULL, "the test synth loads");
    if (h == NULL) {
        printf("    %s\n", err);
        return 1;
    }
    check(strcmp(rack_host_name(h), "Test Synth") == 0, "its name");

    static float l[BLOCK * BLOCKS], r[BLOCK * BLOCKS];
    render(h, NULL, 0, l, r);
    check(rms(l, BLOCK * BLOCKS) < 1e-6, "silent before a note");

    rack_midi_t on = {{0x90, 69, 100}, 3};
    render(h, &on, 1, l, r);
    double p = pitch(l, BLOCK * BLOCKS, RATE);
    check(rms(l, BLOCK * BLOCKS) > 0.3 && rms(r, BLOCK * BLOCKS) > 0.3, "a MIDI note sounds, both channels");
    check(fabs(p - 440.0) < 2.0, "at the note's pitch (A 440)");

    rack_midi_t off = {{0x80, 69, 0}, 3};
    render(h, &off, 1, l, r);
    check(rms(l + BLOCK, BLOCK * (BLOCKS - 1)) < 1e-6, "the note off silences it");

    // a block longer than the plugin was activated for goes in pieces
    static float big_l[4096], big_r[4096];
    rack_midi_t on2 = {{0x90, 81, 100}, 3};
    rack_on_audio_thread = true;
    rack_host_process(h, 4096, &on2, 1, big_l, big_r);
    rack_on_audio_thread = false;
    check(rms(big_l + 2048, 2048) > 0.3, "a block longer than activated for is played whole");

    // the timer it registered runs when dispatched
    int waited = 0;
    for (int i = 0; i < 5; i++) {
        int t = rack_host_timeout_ms(h);
        if (t < 0) break;
        struct timespec ts = {0, (long)(t > 0 ? t : 1) * 1000000L};
        nanosleep(&ts, NULL);
        rack_host_dispatch(h, NULL, 0);
        waited++;
    }
    check(waited == 5, "its timer is due again and again");

    uint8_t *data = NULL;
    size_t size = 0;
    check(rack_host_save_state(h, &data, &size) && size == 2 * sizeof(int), "its state saves");
    rack_on_audio_thread = true;
    rack_host_stop_processing(h);
    rack_on_audio_thread = false;
    rack_host_unload(h);

    h = rack_host_load(s.path, s.id, RATE, 1024, NULL, err, sizeof err);
    check(h != NULL && rack_host_load_state(h, data, size), "loaded again, the state goes back in");
    uint8_t *again = NULL;
    size_t size2 = 0;
    check(h != NULL && rack_host_save_state(h, &again, &size2) && size2 == size && memcmp(again, data, sizeof(int)) == 0,
          "and is the same (the last note, 81)");
    free(data);
    free(again);
    rack_host_unload(h);

    check(rack_host_load(argv[1], NULL, RATE, 1024, NULL, err, sizeof err) == NULL && err[0] != '\0',
          "a file that is no plugin is refused, with a reason");

    if (wrong) {
        printf("%d failed\n", wrong);
        return 1;
    }
    printf("plugin host: all scenarios pass\n");
    return 0;
}
