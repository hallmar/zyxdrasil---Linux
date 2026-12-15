// Two clocks, one sound: the DAW plays the plugin on its own clock and at its own rate,
// norns plays on JACK's (PipeWire's). The bridge (daw_bridge.c) stands between them:
//
//   clock_match_daw   on the bridge's network thread, once for every sound datagram: the
//                     DAW's frames go toward norns, and as many of norns' frames come back
//   clock_match_jack  in the bridge's JACK process callback: hands norns the DAW's frames
//                     and takes norns' sound
//
// Each way is a ring of frames at JACK's rate, with a resampler on the network side
// (libsamplerate). The two clocks are never quite the same (a USB interface and the
// computer's own card drift some parts per million apart), so the resampling ratio is
// steered: by what the ring back to the DAW holds, on average over each quarter second,
// so that at its lowest it runs a little above empty. JACK fills it a period at a time;
// the measure counts that as if it came evenly (by when JACK last wrote), else the DAW's
// calls, falling at much the same point of each period, would see a sawtooth's side for
// its middle. A ring that runs empty all the same makes room for more next time.
//
// `now`: seconds on one steady clock (CLOCK_MONOTONIC), the same for both sides.
//
// No JACK in here: linux/tests/clock_match_test.c runs both sides on made-up clocks.

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct clock_match clock_match_t;

// daw_rate: the DAW's sample rate; jack_rate and jack_period: JACK's. NULL if it can't
clock_match_t *clock_match_new(unsigned daw_rate, unsigned jack_rate, unsigned jack_period);
void clock_match_free(clock_match_t *m);

// network side: `frames` of the DAW's sound (left and right after each other) toward norns;
// `out` gets as many of norns' at the DAW's rate. false while out is silence (at the start,
// until there is enough, and after the ring ran empty)
bool clock_match_daw(clock_match_t *m, const float *in, float *out, int frames, double now);

// JACK side, realtime: to_norns[0..1] get `frames` of the DAW's sound, from_norns[0..1]
// (norns' output) are taken
void clock_match_jack(clock_match_t *m, float *const to_norns[2], const float *const from_norns[2],
                      int frames, double now);

// how fast JACK's clock runs against the DAW's, as learnt so far: parts per million
double clock_match_ppm(const clock_match_t *m);
// the times a ring ran empty: back to the DAW, and toward norns
void clock_match_empties(const clock_match_t *m, long *back, long *toward);
// frames held back to the DAW now (JACK's rate), for the logs and the tests
long clock_match_held(const clock_match_t *m);

#ifdef __cplusplus
}
#endif
