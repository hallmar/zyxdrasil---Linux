/*
 * nb_adapter.h
 *
 * the clock adapter of the plugin bridge on linux: what jack_create_adapter() (libjacknet)
 * does on macOS. PipeWire's jack library has only a stub of it (it returns NULL), so the
 * bridge brings its own, on libsamplerate.
 *
 * two sides, two clocks: the network side runs at the DAW's rate, in blocks as the plugin
 * sends them; the jack side runs in jack's process callback at jack's rate. audio from the
 * DAW goes host -> jack, norns' output jack -> host. each direction is a ring at the DAW's
 * rate with a resampler on the jack side; the fill of the DAW ring steers both
 * resamplers' ratio, so drift between the two clocks never runs a ring empty or full.
 *
 * same calls as jack's adapter: push_and_pull on the network side, pull_and_push in the
 * process callback. planar float buffers, one per channel.
 */

#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct nb_adapter nb_adapter_t;

// host_block: frames per network call; jack_period: frames per process cycle
extern nb_adapter_t *nb_adapter_create(int channels, uint32_t host_block, uint32_t host_rate,
                                       uint32_t jack_period, uint32_t jack_rate);
extern void nb_adapter_destroy(nb_adapter_t *a);

// network side: in (DAW audio) goes to jack, out gets norns' audio. 0 if out is audio,
// -1 if it is silence (not enough yet)
extern int nb_adapter_push_and_pull(nb_adapter_t *a, float **in, float **out, uint32_t frames);

// jack side (process callback, realtime): to gets the DAW audio, from (norns' audio) goes
// to the DAW. 0 if to is audio, -1 if it is silence
extern int nb_adapter_pull_and_push(nb_adapter_t *a, float **to, float **from, uint32_t frames);

// the resampling ratio correction now in use (1.0 = the clocks agree), for logs and tests
extern double nb_adapter_correction(const nb_adapter_t *a);

#ifdef __cplusplus
}
#endif
