/*
 * meter_test.c: the window's audio meter (src/audio/meter.c): DSP is the peak of the last
 * second, DROP counts the dropouts since the start or a reset, and both are shown high when
 * they should be.
 *
 *   cc -I src/audio linux/tests/meter_test.c src/audio/meter.c -lm -o meter_test
 */

#include <math.h>
#include <stdio.h>

#include "meter.h"

static int wrong = 0;

static void check(int ok, const char *what) {
    if (!ok) {
        printf("FAIL %s\n", what);
        wrong++;
    }
}

int main(void) {
    meter_t m;
    meter_init(&m);
    meter_view_t v = meter_view(&m, 0);
    check(v.dsp == -1 && v.drops == 0 && !v.dsp_high && !v.drop_fresh, "before any sample: nothing to show");

    // dropouts before the meter's first sample aren't its
    check(meter_sample(&m, 20, 7, 0) == 0, "the first sample brings no dropouts");
    v = meter_view(&m, 0);
    check(v.dsp == 20 && v.drops == 0, "the first sample: its load, no dropouts");

    // DSP: the peak of the last METER_SAMPLES samples
    meter_sample(&m, 35.6f, 7, 250);
    meter_sample(&m, 10, 7, 500);
    v = meter_view(&m, 500);
    check(v.dsp == 36, "DSP: the peak, rounded");
    for (int i = 0; i < METER_SAMPLES; i++) {
        meter_sample(&m, 12, 7, 750 + 250 * i);
    }
    check(meter_view(&m, 2000).dsp == 12, "DSP: an old peak is gone after METER_SAMPLES samples");
    meter_sample(&m, 85, 7, 2250);
    v = meter_view(&m, 2250);
    check(v.dsp == 85 && v.dsp_high, "DSP 85: high");
    meter_sample(&m, 250, 7, 2500);
    check(meter_view(&m, 2500).dsp == 100, "DSP: never over 100");
    meter_sample(&m, NAN, 7, 2750);
    meter_sample(&m, -3, 7, 3000);
    check(meter_view(&m, 3000).dsp == 100, "DSP: NaN and below 0 count as 0 (the peak is still there)");

    // DROP
    check(meter_sample(&m, 30, 9, 3250) == 2, "two new dropouts are said");
    v = meter_view(&m, 3250);
    check(v.drops == 2 && v.drop_fresh, "DROP 2, fresh");
    check(meter_view(&m, 3250 + METER_FRESH_MS - 1).drop_fresh, "still fresh just before METER_FRESH_MS");
    check(!meter_view(&m, 3250 + METER_FRESH_MS).drop_fresh, "not fresh after METER_FRESH_MS");
    check(meter_sample(&m, 30, 9, 3500) == 0, "no new dropouts");
    meter_sample(&m, 30, 10, 3750);
    check(meter_view(&m, 3750).drops == 3, "DROP 3");

    // a reset (a click): 0, not fresh; then counted on from there
    meter_reset(&m);
    v = meter_view(&m, 3750);
    check(v.drops == 0 && !v.drop_fresh, "reset: DROP 0, not fresh");
    meter_sample(&m, 30, 11, 4000);
    check(meter_view(&m, 4000).drops == 1, "after the reset: counted on");

    // a count that goes down is another counter: from there on, nothing lost or invented
    check(meter_sample(&m, 30, 2, 4250) == 0, "a smaller count brings no dropouts");
    check(meter_view(&m, 4250).drops == 0, "a smaller count: DROP from 0");
    meter_sample(&m, 30, 3, 4500);
    check(meter_view(&m, 4500).drops == 1, "and counted on");

    if (wrong == 0) {
        printf("ok\n");
    }
    return wrong != 0;
}
