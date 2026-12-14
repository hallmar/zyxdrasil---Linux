/*
 * rack_host.h: one CLAP plugin, hosted. the core of plugin_rack (linux/rack/plugin_rack.c),
 * without jack, ALSA or X11, so linux/tests/rack_host_test.c can drive it.
 *
 * threads, as CLAP has them: everything here runs on the main thread except
 * rack_host_process and rack_host_stop_processing, which run on the audio thread (set
 * rack_on_audio_thread there). the main thread is the one that called rack_host_load.
 */

#pragma once

#include <poll.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct rack_host rack_host_t;

// what the host tells its owner (any may be NULL). wake: the plugin asked for the main
// thread (request_callback, a restart, a resize): run rack_host_main soon. thread-safe
typedef struct {
    void *ctx;
    void (*wake)(void *ctx);
} rack_env_t;

// set on the audio thread (the jack process callback) for the plugin's thread-check
extern _Thread_local bool rack_on_audio_thread;

// loads plugin id from the .clap file at path (id NULL: its first plugin), and activates it.
// NULL on failure, with the reason in err
rack_host_t *rack_host_load(const char *path, const char *id, double sample_rate, uint32_t max_frames,
                            const rack_env_t *env, char *err, size_t errn);
// processing must have stopped (rack_host_stop_processing, or never started)
void rack_host_unload(rack_host_t *h);

const char *rack_host_name(const rack_host_t *h);
const char *rack_host_id(const rack_host_t *h);

// audio thread. MIDI messages of 1-3 bytes, all at the start of the block; out: stereo
typedef struct {
    uint8_t data[3];
    uint8_t size;
} rack_midi_t;
void rack_host_process(rack_host_t *h, uint32_t frames, const rack_midi_t *midi, int n_midi, float *out_l,
                       float *out_r);
void rack_host_stop_processing(rack_host_t *h);

// main thread: what the plugin asked for (on_main_thread, a restart once processing stopped:
// returns true when the owner must stop processing, then call rack_host_restart)
bool rack_host_main(rack_host_t *h);
void rack_host_restart(rack_host_t *h);

// the plugin's state, as bytes (free with free()); and back
bool rack_host_save_state(rack_host_t *h, uint8_t **data, size_t *size);
bool rack_host_load_state(rack_host_t *h, const uint8_t *data, size_t size);
// the plugin said its state changed since; cleared by reading
bool rack_host_state_dirty(rack_host_t *h);

// the plugin's window, embedded in an X11 window of the owner's (parent). it is made once
// and then only shown and hidden (some plugins fail when it is made a second time), so the
// parent must stay the same until rack_host_gui_close
bool rack_host_gui_supported(rack_host_t *h);
// shows it (made first, in x11_parent, when it is not made yet); its size in w, ht
bool rack_host_gui_open(rack_host_t *h, unsigned long x11_parent, uint32_t *w, uint32_t *ht);
// hides it; it stays made
void rack_host_gui_hide(rack_host_t *h);
// gone: hidden and destroyed (the parent may go after this)
void rack_host_gui_close(rack_host_t *h);
bool rack_host_gui_is_open(const rack_host_t *h); // shown
bool rack_host_gui_is_made(const rack_host_t *h);
bool rack_host_gui_can_resize(rack_host_t *h);
// the owner's window was resized to w x h: the size the plugin takes (in w, h)
void rack_host_gui_resized(rack_host_t *h, uint32_t *w, uint32_t *ht);
// a size the plugin asked for since (request_resize), else false
bool rack_host_gui_take_resize(rack_host_t *h, uint32_t *w, uint32_t *ht);
// the plugin closed its own window (request_hide, closed), cleared by reading. destroyed:
// the plugin's window is gone (closed with was_destroyed), so rack_host_gui_close is due
bool rack_host_gui_take_closed(rack_host_t *h, bool *destroyed);

// timers and file descriptors the plugin registered (timer-support, posix-fd-support): the
// owner polls these with its own, then calls rack_host_dispatch
int rack_host_poll_fds(const rack_host_t *h, struct pollfd *fds, int max);
int rack_host_timeout_ms(const rack_host_t *h); // until the next timer, -1 if none
void rack_host_dispatch(rack_host_t *h, const struct pollfd *fds, int n);

// every plugin in the .clap files below dirs (two levels deep), except files named in skip:
// found(path, id, name, vendor) for each. dlopens and initialises each file, so run it in a
// process of its own (plugin_rack --scan)
typedef void (*rack_found_fn)(void *ctx, const char *path, const char *id, const char *name, const char *vendor);
void rack_scan(const char *const *dirs, int n_dirs, const char *skip, rack_found_fn found, void *ctx);

#ifdef __cplusplus
}
#endif
