/*
 * plugin_clap_test.c: the Zyxdrasil plugin in a stand-in DAW (a minimal CLAP host).
 *
 * loads build/plugin/Zyxdrasil.clap, plays a 440 Hz sine into it in real time for a few
 * seconds at the DAW rate given (default 44100), with a MIDI note on/off every half second,
 * and reports what comes back: whether the plugin says norns is connected, the level and
 * pitch of its output, and the dropouts after the first second. with Zyxdrasil running
 * (linux/zyxdrasil.sh) and norns' input monitor up, the sine comes back through norns; without
 * it the plugin passes the input through.
 *
 *   cc -std=c11 -O2 -I third-party/DPF/distrho/src linux/tests/plugin_clap_test.c -ldl -lm \
 *      -o /tmp/pct && /tmp/pct build/plugin/Zyxdrasil.clap [seconds] [rate]
 */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "clap/entry.h"
#include "clap/events.h"
#include "clap/ext/params.h"
#include "clap/host.h"
#include "clap/plugin-factory.h"
#include "clap/plugin.h"
#include "clap/process.h"

#define BLOCK 256

static const void *host_get_extension(const clap_host_t *h, const char *id) {
    (void)h;
    (void)id;
    return NULL;
}
static void host_nop(const clap_host_t *h) {
    (void)h;
}

static const clap_host_t host = {
    CLAP_VERSION_INIT, NULL, "plugin_clap_test", "zyxdrasil", "", "1",
    host_get_extension, host_nop, host_nop, host_nop,
};

// the input events of one block: at most one MIDI message
static clap_event_midi_t pending;
static int have_pending = 0;
static uint32_t in_size(const clap_input_events_t *l) {
    (void)l;
    return have_pending;
}
static const clap_event_header_t *in_get(const clap_input_events_t *l, uint32_t i) {
    (void)l;
    return i == 0 && have_pending ? &pending.header : NULL;
}
static bool out_push(const clap_output_events_t *l, const clap_event_header_t *e) {
    (void)l;
    (void)e;
    return true;
}

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1] : "build/plugin/Zyxdrasil.clap";
    double seconds = argc > 2 ? atof(argv[2]) : 6;
    double rate = argc > 3 ? atof(argv[3]) : 44100;

    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (lib == NULL) {
        fprintf(stderr, "cannot load %s: %s\n", path, dlerror());
        return 1;
    }
    const clap_plugin_entry_t *entry = dlsym(lib, "clap_entry");
    if (entry == NULL || !entry->init(path)) {
        fprintf(stderr, "no clap entry\n");
        return 1;
    }
    const clap_plugin_factory_t *factory = entry->get_factory(CLAP_PLUGIN_FACTORY_ID);
    const clap_plugin_descriptor_t *desc = factory->get_plugin_descriptor(factory, 0);
    printf("plugin: %s (%s), %u in this file\n", desc->name, desc->id, factory->get_plugin_count(factory));
    const clap_plugin_t *p = factory->create_plugin(factory, &host, desc->id);
    if (p == NULL || !p->init(p)) {
        fprintf(stderr, "cannot create the plugin\n");
        return 1;
    }
    const clap_plugin_params_t *params = p->get_extension(p, CLAP_EXT_PARAMS);
    clap_id connected_id = 0;
    if (params != NULL && params->count(p) > 0) {
        clap_param_info_t info;
        params->get_info(p, 0, &info);
        connected_id = info.id;
        printf("parameter: %s\n", info.name);
    }
    if (!p->activate(p, rate, 32, BLOCK) || !p->start_processing(p)) {
        fprintf(stderr, "cannot activate\n");
        return 1;
    }

    float in_l[BLOCK], in_r[BLOCK], out_l[BLOCK], out_r[BLOCK];
    float *ins[2] = {in_l, in_r}, *outs[2] = {out_l, out_r};
    clap_audio_buffer_t ain = {ins, NULL, 2, 0, 0}, aout = {outs, NULL, 2, 0, 0};
    clap_input_events_t in_ev = {NULL, in_size, in_get};
    clap_output_events_t out_ev = {NULL, out_push};
    clap_process_t proc;
    memset(&proc, 0, sizeof(proc));
    proc.frames_count = BLOCK;
    proc.audio_inputs = &ain;
    proc.audio_outputs = &aout;
    proc.audio_inputs_count = 1;
    proc.audio_outputs_count = 1;
    proc.in_events = &in_ev;
    proc.out_events = &out_ev;

    long n = 0, blocks = (long)(seconds * rate / BLOCK), silent = 0, counted = 0, notes = 0;
    double sum2 = 0, last = 0, t0 = now();
    long cross = 0, first = -1, last_cross = 0, measured = 0;
    double conn = 0;
    for (long b = 0; b < blocks; b++) {
        // real time: a DAW calls once per block
        double due = t0 + b * BLOCK / rate, wait = due - now();
        if (wait > 0) {
            struct timespec ts = {(time_t)wait, (long)((wait - (time_t)wait) * 1e9)};
            nanosleep(&ts, NULL);
        }
        for (int i = 0; i < BLOCK; i++, n++) {
            in_l[i] = in_r[i] = 0.3f * (float)sin(2 * M_PI * 440 * n / rate);
        }
        // a note every half second: on, then off a quarter second later
        long period = (long)(rate / 2), at = (b * BLOCK) % period;
        have_pending = 0;
        if (at < BLOCK || (at >= period / 2 && at < period / 2 + BLOCK)) {
            int on = at < BLOCK;
            pending.header = (clap_event_header_t){sizeof(clap_event_midi_t), 0, CLAP_CORE_EVENT_SPACE_ID,
                                                   CLAP_EVENT_MIDI, 0};
            pending.port_index = 0;
            pending.data[0] = on ? 0x90 : 0x80;
            pending.data[1] = (uint8_t)(60 + (b * BLOCK / period) % 12);
            pending.data[2] = on ? 100 : 0;
            have_pending = 1;
            notes += on;
        }
        proc.steady_time = n - BLOCK;
        p->process(p, &proc);
        if (b * BLOCK > rate) { // after the first second
            double e = 0;
            for (int i = 0; i < BLOCK; i++) {
                e += out_l[i] * out_l[i];
                // the pitch of every two seconds on its own
                static long w_first = -1, w_last = 0, w_cross = 0, w_start = 0;
                if (last < 0 && out_l[i] >= 0) {
                    if (w_first < 0) {
                        w_first = measured;
                    }
                    w_last = measured;
                    w_cross++;
                }
                if (measured - w_start >= 2 * rate) {
                    if (w_cross > 1) {
                        printf("  %4.1f s: %.3f Hz\n", (double)measured / rate + 1,
                               (w_cross - 1) * rate / (w_last - w_first));
                    }
                    w_start = measured;
                    w_first = -1;
                    w_cross = 0;
                }
                if (last < 0 && out_l[i] >= 0) {
                    if (first < 0) {
                        first = measured;
                    }
                    last_cross = measured;
                    cross++;
                }
                last = out_l[i];
                measured++;
            }
            sum2 += e;
            counted += BLOCK;
            silent += e < 1e-9;
            if (params != NULL) {
                params->get_value(p, connected_id, &conn);
            }
        }
    }
    double rms = sqrt(sum2 / (counted > 0 ? counted : 1));
    double hz = cross > 1 ? (cross - 1) * rate / (last_cross - first) : 0;
    printf("daw rate %.0f Hz, %.1f s, %ld notes sent\n", rate, seconds, notes);
    printf("connected %.0f, output rms %.4f (input 0.2121), pitch %.2f Hz, silent blocks %ld of %ld\n", conn, rms,
           hz, silent, counted / BLOCK);

    p->stop_processing(p);
    p->deactivate(p);
    p->destroy(p);
    entry->deinit();
    dlclose(lib);
    return 0;
}
