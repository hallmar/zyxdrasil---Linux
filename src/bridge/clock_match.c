// Two clocks, one sound: see clock_match.h.

#include "clock_match.h"

#include <math.h>
#include <samplerate.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define RING_FRAMES 16384     // each way, at JACK's rate: a power of two
#define CHUNK_FRAMES 1024     // the most taken from the ring back for one conversion
#define STAGE_FRAMES 4096     // norns' frames at the DAW's rate, made and not sent yet
#define STEP_FRAMES 64        // what an empty ring adds to its reserve
#define MOST_RESERVE 4096     // and the most it may hold back
#define STEER_MOST 2000e-6    // the steering goes no further than this
#define KEEP 8.0             // proportional: ppm for each frame the ring runs high (or low)
#define GATHER 1.6           // integral: ppm for each frame, each second
#define GATHER_WITHIN 128    // and only while the ring is this close to its mark (frames)
#define WOBBLE_FOLLOW 0.1    // how quickly the lowest point's usual wobble is learnt
#define WOBBLES 3.0          // and how many of them the mark keeps above the reserve
#define WOBBLE_FIRST 32.0    // what it is taken to be until it is learnt (frames)
#define BURST_GAP 0.001      // the DAW's datagrams closer together than this (s): one burst

//// a ring of stereo frames: one side writes, the other reads

typedef struct {
    float *frames; // RING_FRAMES of them, left and right
    atomic_size_t in, out;
} ring_t;

static size_t ring_held(ring_t *r) {
    return atomic_load_explicit(&r->in, memory_order_acquire) - atomic_load_explicit(&r->out, memory_order_acquire);
}

// n frames from `left` and `right`, each `stride` floats apart; fewer if there's no room
static size_t ring_put(ring_t *r, const float *left, const float *right, size_t stride, size_t n) {
    size_t at = atomic_load_explicit(&r->in, memory_order_relaxed);
    size_t room = RING_FRAMES - (at - atomic_load_explicit(&r->out, memory_order_acquire));
    if (n > room) {
        n = room;
    }
    for (size_t i = 0; i < n; i++) {
        size_t k = ((at + i) & (RING_FRAMES - 1)) * 2;
        r->frames[k] = left[i * stride];
        r->frames[k + 1] = right[i * stride];
    }
    atomic_store_explicit(&r->in, at + n, memory_order_release);
    return n;
}

// n frames into `left` and `right` (each `stride` floats apart), or fewer if it holds fewer;
// NULL drops them
static size_t ring_get(ring_t *r, float *left, float *right, size_t stride, size_t n) {
    size_t at = atomic_load_explicit(&r->out, memory_order_relaxed);
    size_t held = atomic_load_explicit(&r->in, memory_order_acquire) - at;
    if (n > held) {
        n = held;
    }
    for (size_t i = 0; left != NULL && i < n; i++) {
        size_t k = ((at + i) & (RING_FRAMES - 1)) * 2;
        left[i * stride] = r->frames[k];
        right[i * stride] = r->frames[k + 1];
    }
    atomic_store_explicit(&r->out, at + n, memory_order_release);
    return n;
}

static void ring_put_silence(ring_t *r, size_t n) {
    static const float nothing = 0.0f;
    ring_put(r, &nothing, &nothing, 0, n);
}

//// the match

struct clock_match {
    double nominal;          // JACK's frames per DAW frame, as the rates say
    double jack_rate;
    double steer;            // and how much faster JACK's clock runs: 1 + ppm / 1e6
    double gathered;         // the integral part of it
    unsigned daw_rate;
    size_t period;

    ring_t toward, back;     // to norns and back to the DAW, at JACK's rate
    SRC_STATE *into, *outof; // DAW -> JACK rate, JACK -> DAW rate
    float *made;             // the DAW's frames at JACK's rate, on their way into `toward`
    float *chunk;            // norns' frames out of `back`, on their way to the DAW's rate
    size_t chunk_held, chunk_used;
    float *stage;            // norns' frames at the DAW's rate, not sent yet
    size_t staged;

    bool playing;            // back to the DAW: started (else filling up first)
    bool warming;            // its first quarter second: silent, measuring what it needs
    size_t reserve;          // what `back` keeps at its lowest, at JACK's rate
    size_t lowest;           // the lowest it ran this quarter second
    double lowest_evenly;    // and the lowest, as if JACK wrote evenly
    long quarter_left;       // DAW frames to the end of this quarter second
    double low_before;       // the lowest (even measure) the quarter before (NAN: none), and
    double wobble;           // how much it moves from one quarter to the next, on average
    double burst_began;      // when the DAW's latest burst of datagrams began (`now`)
    double burst, burst_most; // what it took, and the most one took (JACK's frames)
    long bursts;             // the bursts begun so far: from 2 on, one whole one has been seen
    atomic_bool toward_open; // JACK takes from `toward` (before, norns hears silence)

    _Atomic double wrote_at;    // when JACK last wrote into `back` (`now`), and how much
    atomic_size_t wrote;
    atomic_long toward_empty;   // JACK found `toward` short: counted by the JACK side
    long toward_seen;           // and how many of those the network side made up for
    long back_empty;
    size_t toward_reserve;
};

static void *zeroed(size_t n) {
    return calloc(n, sizeof(float));
}

clock_match_t *clock_match_new(unsigned daw_rate, unsigned jack_rate, unsigned jack_period) {
    if (daw_rate == 0 || jack_rate == 0 || jack_period == 0 || jack_period > RING_FRAMES / 4) {
        return NULL;
    }
    clock_match_t *m = calloc(1, sizeof *m);
    if (m == NULL) {
        return NULL;
    }
    m->nominal = (double)jack_rate / daw_rate;
    m->jack_rate = jack_rate;
    m->steer = 1.0;
    m->daw_rate = daw_rate;
    m->period = jack_period;
    m->toward.frames = zeroed(RING_FRAMES * 2);
    m->back.frames = zeroed(RING_FRAMES * 2);
    m->made = zeroed(RING_FRAMES * 2);
    m->chunk = zeroed(CHUNK_FRAMES * 2);
    m->stage = zeroed(STAGE_FRAMES * 2);
    int error = 0;
    m->into = src_new(SRC_SINC_FASTEST, 2, &error);
    m->outof = src_new(SRC_SINC_FASTEST, 2, &error);
    if (m->toward.frames == NULL || m->back.frames == NULL || m->made == NULL || m->chunk == NULL ||
        m->stage == NULL || m->into == NULL || m->outof == NULL) {
        clock_match_free(m);
        return NULL;
    }
    m->reserve = STEP_FRAMES;
    m->toward_reserve = STEP_FRAMES;
    m->lowest = SIZE_MAX;
    m->lowest_evenly = INFINITY;
    m->burst_began = -INFINITY;
    m->low_before = NAN;
    m->wobble = WOBBLE_FIRST;
    m->quarter_left = daw_rate / 4;
    return m;
}

void clock_match_free(clock_match_t *m) {
    if (m == NULL) {
        return;
    }
    if (m->into != NULL) {
        src_delete(m->into);
    }
    if (m->outof != NULL) {
        src_delete(m->outof);
    }
    free(m->toward.frames);
    free(m->back.frames);
    free(m->made);
    free(m->chunk);
    free(m->stage);
    free(m);
}

static double clamp(double v, double most) {
    return v > most ? most : v < -most ? -most : v;
}

// once a quarter second: steer `back` toward running, at its lowest, at its reserve. The
// lowest by the even measure: that is never more than what the ring holds (JACK's next
// period only adds to it), and it doesn't hang on where the DAW's calls fall in JACK's
// period, as the lowest of what it holds does
static void steer(clock_match_t *m) {
    if (m->lowest_evenly == INFINITY) {
        m->quarter_left += m->daw_rate / 4;
        return;
    }
    // the mark: the reserve, and room for how much the lowest point wobbles (the DAW's and
    // JACK's calls come late now and then). Measured from one quarter to the next, which a
    // slow change (the steering at work) hardly moves, and not in the first quarter
    double low = m->lowest_evenly;
    if (!m->warming) {
        if (!isnan(m->low_before)) {
            m->wobble += WOBBLE_FOLLOW * (fabs(low - m->low_before) - m->wobble);
        }
        m->low_before = low;
    }
    double off = low - ((double)m->reserve + WOBBLES * m->wobble); // frames too many (or too few)
    if (m->warming || off > 2048) {
        // the first quarter (silent), or far too much held (the DAW paused): drop what is
        // over at once, rather than steer it away over minutes
        if (off > 0) {
            ring_get(&m->back, NULL, NULL, 2, (size_t)off);
        }
        m->warming = false;
    } else {
        // the integral gathers only near the mark, so a large error at the start doesn't
        // wind it up to where it takes minutes to come back from
        if (fabs(off) < GATHER_WITHIN) {
            m->gathered = clamp(m->gathered + GATHER * 1e-6 * off * 0.25, STEER_MOST);
        }
        m->steer = 1.0 + clamp(m->gathered + KEEP * 1e-6 * off, STEER_MOST);
    }
    m->lowest = SIZE_MAX;
    m->lowest_evenly = INFINITY;
    m->quarter_left += m->daw_rate / 4;
}

// the DAW's frames toward norns, at JACK's rate
static void toward_norns(clock_match_t *m, const float *in, int frames) {
    SRC_DATA d = {
        .data_in = in,
        .input_frames = frames,
        .data_out = m->made,
        .output_frames = RING_FRAMES,
        .src_ratio = m->nominal * m->steer,
    };
    if (src_process(m->into, &d) == 0) {
        ring_put(&m->toward, m->made, m->made + 1, 2, (size_t)d.output_frames_gen);
    }
    // JACK found it short: it keeps more from now on, and gets it now
    long empty = atomic_load(&m->toward_empty);
    if (empty != m->toward_seen) {
        m->toward_seen = empty;
        if (m->toward_reserve < MOST_RESERVE) {
            m->toward_reserve += STEP_FRAMES;
        }
        ring_put_silence(&m->toward, m->toward_reserve);
    }
}

// `frames` of norns' sound at the DAW's rate into m->stage; false if `back` ran empty
static bool make_back(clock_match_t *m, int frames) {
    double ratio = 1.0 / (m->nominal * m->steer);
    while (m->staged < (size_t)frames) {
        if (m->chunk_used == m->chunk_held) {
            // enough of JACK's frames for what is missing, and a little over
            size_t need = (size_t)ceil((frames - m->staged) / ratio) + 4;
            if (need > CHUNK_FRAMES) {
                need = CHUNK_FRAMES;
            }
            m->chunk_held = ring_get(&m->back, m->chunk, m->chunk + 1, 2, need);
            m->chunk_used = 0;
            if (m->chunk_held == 0) {
                return false;
            }
        }
        SRC_DATA d = {
            .data_in = m->chunk + m->chunk_used * 2,
            .input_frames = (long)(m->chunk_held - m->chunk_used),
            .data_out = m->stage + m->staged * 2,
            .output_frames = (long)(STAGE_FRAMES - m->staged),
            .src_ratio = ratio,
        };
        if (src_process(m->outof, &d) != 0) {
            return false;
        }
        m->chunk_used += (size_t)d.input_frames_used;
        m->staged += (size_t)d.output_frames_gen;
    }
    return true;
}

// what `back` holds now, and as if JACK had written into it evenly: what it wrote last,
// less the part of it an even stream wouldn't have brought yet
static size_t held_now(clock_match_t *m, double now, double *evenly) {
    for (;;) {
        double at = atomic_load(&m->wrote_at);
        size_t wrote = atomic_load(&m->wrote);
        size_t held = ring_held(&m->back);
        if (atomic_load(&m->wrote_at) != at) {
            continue; // JACK wrote meanwhile
        }
        double since = (now - at) * m->jack_rate;
        if (since < 0) {
            since = 0;
        }
        if (since > (double)wrote) {
            since = (double)wrote;
        }
        *evenly = (double)held - (double)wrote + since;
        return held;
    }
}

// the first whole burst has come: norns starts to hear the DAW, from a ring holding what
// JACK takes in a period and the DAW brings in a burst (JACK hasn't taken from it yet, so
// this side may drop from it too)
static void open_toward(clock_match_t *m) {
    size_t want = m->period + (size_t)ceil(m->burst_most) + m->toward_reserve;
    size_t held = ring_held(&m->toward);
    if (held < want) {
        ring_put_silence(&m->toward, want - held);
    } else {
        ring_get(&m->toward, NULL, NULL, 2, held - want);
    }
    atomic_store(&m->toward_open, true);
}

bool clock_match_daw(clock_match_t *m, const float *in, float *out, int frames, double now) {
    // the DAW sends its buffer's worth at once: how much a burst takes from the ring
    double takes = frames * m->nominal * m->steer;
    if (now - m->burst_began > BURST_GAP) {
        m->burst_began = now;
        m->burst = 0;
        m->bursts++;
    }
    m->burst += takes;
    if (m->burst > m->burst_most) {
        m->burst_most = m->burst;
    }
    if (m->bursts >= 2 && !atomic_load(&m->toward_open)) {
        open_toward(m);
    }
    toward_norns(m, in, frames);

    double evenly;
    size_t held = held_now(m, now, &evenly);
    size_t start_at = m->reserve + m->period + (size_t)ceil(m->burst_most);

    if (!m->playing) {
        if (m->bursts < 2 || held < start_at) {
            memset(out, 0, (size_t)frames * 2 * sizeof(float));
            return false;
        }
        // begin with just enough: drop what piled up while waiting
        ring_get(&m->back, NULL, NULL, 2, held - start_at);
        held = start_at;
        m->playing = true;
        m->warming = true;
        m->quarter_left = m->daw_rate / 4;
        m->lowest = SIZE_MAX;
        m->lowest_evenly = INFINITY;
    }

    if (!make_back(m, frames)) {
        // ran empty: silence, keep more from now on, and fill up again
        m->back_empty++;
        if (m->reserve < MOST_RESERVE) {
            m->reserve += STEP_FRAMES;
        }
        m->playing = false;
        m->staged = 0;
        memset(out, 0, (size_t)frames * 2 * sizeof(float));
        return false;
    }
    // how low it ran: after taking (the last datagram of a burst leaves it at its lowest)
    held = held_now(m, now, &evenly);
    if (held < m->lowest) {
        m->lowest = held;
    }
    if (evenly < m->lowest_evenly) {
        m->lowest_evenly = evenly;
    }

    bool sound = !m->warming;
    if (sound) {
        memcpy(out, m->stage, (size_t)frames * 2 * sizeof(float));
    } else {
        memset(out, 0, (size_t)frames * 2 * sizeof(float));
    }
    m->staged -= (size_t)frames;
    memmove(m->stage, m->stage + frames * 2, m->staged * 2 * sizeof(float));

    m->quarter_left -= frames;
    if (m->quarter_left <= 0) {
        steer(m);
    }
    return sound;
}

void clock_match_jack(clock_match_t *m, float *const to_norns[2], const float *const from_norns[2], int frames,
                      double now) {
    size_t got = 0;
    if (atomic_load(&m->toward_open)) {
        got = ring_get(&m->toward, to_norns[0], to_norns[1], 1, (size_t)frames);
        if (got < (size_t)frames) {
            atomic_fetch_add(&m->toward_empty, 1);
        }
    }
    if (got < (size_t)frames) {
        memset(to_norns[0] + got, 0, (frames - got) * sizeof(float));
        memset(to_norns[1] + got, 0, (frames - got) * sizeof(float));
    }
    atomic_store(&m->wrote, ring_put(&m->back, from_norns[0], from_norns[1], 1, (size_t)frames));
    atomic_store(&m->wrote_at, now);
}

double clock_match_ppm(const clock_match_t *m) {
    return m->gathered * 1e6;
}

void clock_match_empties(const clock_match_t *m, long *back, long *toward) {
    *back = m->back_empty;
    *toward = atomic_load(&((clock_match_t *)m)->toward_empty);
}

long clock_match_held(const clock_match_t *m) {
    return (long)ring_held(&((clock_match_t *)m)->back);
}
