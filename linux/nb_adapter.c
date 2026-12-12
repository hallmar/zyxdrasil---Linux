/*
 * nb_adapter.c: see nb_adapter.h
 */

#include <math.h>
#include <samplerate.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "nb_adapter.h"

#define RING_FRAMES 16384 // a power of two, about 1/3 s at 48 kHz
#define MAX_FRAMES 8192   // most frames one call may bring
#define CHUNK 256         // DAW frames fed to the jack-side resampler at a time
// ratio correction: per frame of DAW ring fill away from its target, and its limit
#define DRIFT_GAIN 4e-6
#define DRIFT_LIMIT 0.005
#define DRIFT_SMOOTH 0.01 // the fill's low-pass, per jack cycle

// single producer / single consumer ring of interleaved frames
typedef struct {
    float *buf;
    int ch;
    atomic_uint w, r; // frame counters, wrap freely
} ring_t;

static int ring_init(ring_t *r, int ch) {
    r->buf = (float *)calloc((size_t)RING_FRAMES * ch, sizeof(float));
    r->ch = ch;
    atomic_init(&r->w, 0);
    atomic_init(&r->r, 0);
    return r->buf != NULL ? 0 : -1;
}

static uint32_t ring_fill(ring_t *r) {
    return atomic_load_explicit(&r->w, memory_order_acquire) - atomic_load_explicit(&r->r, memory_order_acquire);
}

static uint32_t ring_space(ring_t *r) {
    return RING_FRAMES - ring_fill(r);
}

static void ring_write(ring_t *r, const float *src, uint32_t n) {
    uint32_t w = atomic_load_explicit(&r->w, memory_order_relaxed);
    for (uint32_t i = 0; i < n; i++, w++) {
        memcpy(r->buf + (size_t)(w & (RING_FRAMES - 1)) * r->ch, src + (size_t)i * r->ch, r->ch * sizeof(float));
    }
    atomic_store_explicit(&r->w, w, memory_order_release);
}

static void ring_read(ring_t *r, float *dst, uint32_t n) {
    uint32_t rd = atomic_load_explicit(&r->r, memory_order_relaxed);
    for (uint32_t i = 0; i < n; i++, rd++) {
        memcpy(dst + (size_t)i * r->ch, r->buf + (size_t)(rd & (RING_FRAMES - 1)) * r->ch, r->ch * sizeof(float));
    }
    atomic_store_explicit(&r->r, rd, memory_order_release);
}

struct nb_adapter {
    int ch;
    double base_in;  // jack frames per DAW frame (DAW -> jack resampler)
    double base_out; // DAW frames per jack frame (jack -> DAW resampler)
    ring_t to_jack;   // DAW audio, DAW rate: network side writes, jack side reads
    ring_t from_jack; // norns' audio, DAW rate: jack side writes, network side reads
    uint32_t in_target;  // DAW ring fill the jack side keeps
    uint32_t out_target; // norns ring fill before the network side plays it

    // jack side only
    SRC_STATE *src_in, *src_out;
    float *in_chunk;  // DAW frames being resampled
    uint32_t in_pos, in_len;
    float *jack_buf;  // interleaved jack frames
    float *host_buf;  // interleaved DAW-rate frames from the out resampler
    size_t host_cap;
    double fill_avg;
    int in_primed;
    _Atomic double correction;

    // network side only
    float *net_buf;
    int out_primed;
};

nb_adapter_t *nb_adapter_create(int channels, uint32_t host_block, uint32_t host_rate, uint32_t jack_period,
                                uint32_t jack_rate) {
    if (channels < 1 || host_rate == 0 || jack_rate == 0) {
        return NULL;
    }
    nb_adapter_t *a = (nb_adapter_t *)calloc(1, sizeof(nb_adapter_t));
    if (a == NULL) {
        return NULL;
    }
    a->ch = channels;
    a->base_in = (double)jack_rate / host_rate;
    a->base_out = (double)host_rate / jack_rate;
    // a jack cycle takes this many DAW frames; the DAW brings them in blocks
    uint32_t cycle = (uint32_t)ceil(jack_period * a->base_out);
    a->in_target = 2 * host_block + cycle;
    a->out_target = 2 * host_block + cycle;
    a->fill_avg = a->in_target;
    atomic_init(&a->correction, 1.0);
    a->host_cap = (size_t)ceil(MAX_FRAMES * a->base_out * (1 + 2 * DRIFT_LIMIT)) + 64;

    int err = 0;
    a->src_in = src_new(SRC_SINC_FASTEST, channels, &err);
    a->src_out = src_new(SRC_SINC_FASTEST, channels, &err);
    a->in_chunk = (float *)calloc((size_t)CHUNK * channels, sizeof(float));
    a->jack_buf = (float *)calloc((size_t)MAX_FRAMES * channels, sizeof(float));
    a->host_buf = (float *)calloc(a->host_cap * channels, sizeof(float));
    a->net_buf = (float *)calloc((size_t)MAX_FRAMES * channels, sizeof(float));
    if (a->src_in == NULL || a->src_out == NULL || a->in_chunk == NULL || a->jack_buf == NULL ||
        a->host_buf == NULL || a->net_buf == NULL || ring_init(&a->to_jack, channels) != 0 ||
        ring_init(&a->from_jack, channels) != 0) {
        nb_adapter_destroy(a);
        return NULL;
    }
    return a;
}

void nb_adapter_destroy(nb_adapter_t *a) {
    if (a == NULL) {
        return;
    }
    if (a->src_in != NULL) {
        src_delete(a->src_in);
    }
    if (a->src_out != NULL) {
        src_delete(a->src_out);
    }
    free(a->in_chunk);
    free(a->jack_buf);
    free(a->host_buf);
    free(a->net_buf);
    free(a->to_jack.buf);
    free(a->from_jack.buf);
    free(a);
}

static void interleave(float *dst, float **src, int ch, uint32_t n) {
    for (uint32_t i = 0; i < n; i++) {
        for (int c = 0; c < ch; c++) {
            dst[(size_t)i * ch + c] = src[c][i];
        }
    }
}

static void deinterleave(float **dst, const float *src, int ch, uint32_t n) {
    for (uint32_t i = 0; i < n; i++) {
        for (int c = 0; c < ch; c++) {
            dst[c][i] = src[(size_t)i * ch + c];
        }
    }
}

static void silence(float **dst, int ch, uint32_t n) {
    for (int c = 0; c < ch; c++) {
        memset(dst[c], 0, n * sizeof(float));
    }
}

int nb_adapter_push_and_pull(nb_adapter_t *a, float **in, float **out, uint32_t frames) {
    if (frames > MAX_FRAMES) {
        silence(out, a->ch, frames);
        return -1;
    }
    // the DAW's audio: dropped if jack has stopped taking it
    if (ring_space(&a->to_jack) >= frames) {
        interleave(a->net_buf, in, a->ch, frames);
        ring_write(&a->to_jack, a->net_buf, frames);
    }
    uint32_t fill = ring_fill(&a->from_jack);
    if (!a->out_primed && fill >= a->out_target) {
        a->out_primed = 1;
    }
    if (!a->out_primed || fill < frames) {
        a->out_primed = 0;
        silence(out, a->ch, frames);
        return -1;
    }
    ring_read(&a->from_jack, a->net_buf, frames);
    deinterleave(out, a->net_buf, a->ch, frames);
    return 0;
}

// DAW audio at jack's rate into jack_buf; 0, or -1 if the DAW ring ran dry
static int pull_from_daw(nb_adapter_t *a, uint32_t frames, double ratio) {
    uint32_t done = 0;
    while (done < frames) {
        if (a->in_pos >= a->in_len) {
            uint32_t avail = ring_fill(&a->to_jack);
            if (avail == 0) {
                break;
            }
            a->in_len = avail < CHUNK ? avail : CHUNK;
            a->in_pos = 0;
            ring_read(&a->to_jack, a->in_chunk, a->in_len);
        }
        SRC_DATA d;
        memset(&d, 0, sizeof(d));
        d.data_in = a->in_chunk + (size_t)a->in_pos * a->ch;
        d.input_frames = a->in_len - a->in_pos;
        d.data_out = a->jack_buf + (size_t)done * a->ch;
        d.output_frames = frames - done;
        d.src_ratio = ratio;
        if (src_process(a->src_in, &d) != 0 || (d.input_frames_used == 0 && d.output_frames_gen == 0)) {
            break;
        }
        a->in_pos += (uint32_t)d.input_frames_used;
        done += (uint32_t)d.output_frames_gen;
    }
    if (done < frames) {
        memset(a->jack_buf + (size_t)done * a->ch, 0, (size_t)(frames - done) * a->ch * sizeof(float));
        return -1;
    }
    return 0;
}

// norns' audio (jack_buf, jack rate) to the DAW ring at the DAW's rate
static void push_to_daw(nb_adapter_t *a, uint32_t frames, double ratio) {
    uint32_t used = 0;
    while (used < frames) {
        SRC_DATA d;
        memset(&d, 0, sizeof(d));
        d.data_in = a->jack_buf + (size_t)used * a->ch;
        d.input_frames = frames - used;
        d.data_out = a->host_buf;
        d.output_frames = (long)a->host_cap;
        d.src_ratio = ratio;
        if (src_process(a->src_out, &d) != 0 || (d.input_frames_used == 0 && d.output_frames_gen == 0)) {
            return;
        }
        used += (uint32_t)d.input_frames_used;
        uint32_t gen = (uint32_t)d.output_frames_gen;
        // the DAW is not taking it (stopped, or far behind): keep the ring short
        if (ring_fill(&a->from_jack) + gen <= 4 * a->out_target && ring_space(&a->from_jack) >= gen) {
            ring_write(&a->from_jack, a->host_buf, gen);
        }
    }
}

int nb_adapter_pull_and_push(nb_adapter_t *a, float **to, float **from, uint32_t frames) {
    if (frames > MAX_FRAMES) {
        silence(to, a->ch, frames);
        return -1;
    }
    // the clocks' drift from the DAW ring's fill: fuller than its target, the DAW is
    // faster than jack, so both sides take more DAW frames per jack frame
    uint32_t fill = ring_fill(&a->to_jack) + (a->in_len - a->in_pos);
    a->fill_avg += DRIFT_SMOOTH * ((double)fill - a->fill_avg);
    double corr = 1.0 + DRIFT_GAIN * (a->fill_avg - a->in_target);
    corr = corr < 1.0 - DRIFT_LIMIT ? 1.0 - DRIFT_LIMIT : corr > 1.0 + DRIFT_LIMIT ? 1.0 + DRIFT_LIMIT : corr;
    atomic_store_explicit(&a->correction, corr, memory_order_relaxed);

    // norns' audio to the DAW, always (the DAW side primes itself)
    interleave(a->jack_buf, from, a->ch, frames);
    push_to_daw(a, frames, a->base_out * corr);

    // the DAW's audio to norns, once enough is buffered
    if (!a->in_primed && fill >= a->in_target) {
        a->in_primed = 1;
        a->fill_avg = fill;
    }
    if (!a->in_primed) {
        silence(to, a->ch, frames);
        return -1;
    }
    int r = pull_from_daw(a, frames, a->base_in / corr);
    if (r != 0) {
        a->in_primed = 0; // ran dry: wait for the target again
    }
    deinterleave(to, a->jack_buf, a->ch, frames);
    return r;
}

double nb_adapter_correction(const nb_adapter_t *a) {
    return atomic_load_explicit(&((nb_adapter_t *)a)->correction, memory_order_relaxed);
}
