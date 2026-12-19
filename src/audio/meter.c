// the audio meter: see meter.h.

#include "meter.h"

#include <math.h>
#include <string.h>

void meter_init(meter_t *m) {
    memset(m, 0, sizeof *m);
    m->last_drop_ms = -1;
}

unsigned meter_sample(meter_t *m, float load, unsigned dropouts, long now_ms) {
    if (!(load >= 0)) { // NaN too
        load = 0;
    }
    m->loads[m->next] = load > 100 ? 100 : load;
    m->next = (m->next + 1) % METER_SAMPLES;
    if (m->count < METER_SAMPLES) {
        m->count++;
    }
    // the first sample, or a count that went down (it only grows, so it is another
    // counter): counted from here
    if (!m->started || dropouts < m->last) {
        m->started = true;
        m->last = m->base = dropouts;
        return 0;
    }
    unsigned fresh = dropouts - m->last;
    m->last = dropouts;
    if (fresh > 0) {
        m->last_drop_ms = now_ms;
    }
    return fresh;
}

void meter_reset(meter_t *m) {
    m->base = m->last;
    m->last_drop_ms = -1;
}

meter_view_t meter_view(const meter_t *m, long now_ms) {
    meter_view_t v = {.dsp = -1};
    if (m->count > 0) {
        float peak = 0;
        for (int i = 0; i < m->count; i++) {
            if (m->loads[i] > peak) {
                peak = m->loads[i];
            }
        }
        v.dsp = (int)lroundf(peak);
    }
    v.drops = m->last - m->base;
    v.dsp_high = v.dsp >= METER_HIGH;
    v.drop_fresh = m->last_drop_ms >= 0 && now_ms - m->last_drop_ms < METER_FRESH_MS;
    return v;
}
