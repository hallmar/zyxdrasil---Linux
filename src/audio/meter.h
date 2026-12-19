// the audio meter in Zyxdrasil's window (DSP and DROP): what it shows, from samples of the
// graph's load and its dropout count (input_router_load) taken a few times a second.
//
//   DSP   the highest load of the last METER_SAMPLES samples, in whole percent: a peak,
//         as the load jumps from cycle to cycle and a dropout comes at its peaks
//   DROP  the dropouts since the meter started or was reset (a click on it)
//
// no threads and no JACK here: linux/tests/meter_test.c tests it on its own.
#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define METER_SAMPLES 4  // a second of samples at 4 a second
#define METER_HIGH 80    // DSP from here on is shown high
#define METER_FRESH_MS 5000 // DROP is shown high this long after a dropout

typedef struct {
    float loads[METER_SAMPLES];
    int count, next;
    bool started;
    unsigned last;    // the count the last sample had (dropouts before the first aren't the meter's)
    unsigned base;    // the count at the last reset
    long last_drop_ms; // when the last dropout was seen; -1 never
} meter_t;

void meter_init(meter_t *m);

// a sample at now_ms: the load (0-100) and the count of dropouts so far. returns how many
// dropouts came since the sample before (0 for the first)
unsigned meter_sample(meter_t *m, float load, unsigned dropouts, long now_ms);

// DROP is 0 again
void meter_reset(meter_t *m);

// what the window shows at now_ms
typedef struct {
    int dsp;        // whole percent, the peak of the last samples; -1 before any
    unsigned drops; // since the start or the reset
    bool dsp_high;  // dsp >= METER_HIGH
    bool drop_fresh; // a dropout in the last METER_FRESH_MS
} meter_view_t;

meter_view_t meter_view(const meter_t *m, long now_ms);

#ifdef __cplusplus
}
#endif
