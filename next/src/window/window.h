// Zyxdrasil's window: norns' 128x64 screen on the computer's display, and the computer's
// keyboard into norns.
//
// One thread of its own owns SDL: it opens the window, draws each new frame, and turns the
// keyboard into the calls below. norns reaches it through its "screen:sdl" and "input:sdl"
// slots (norns_slots.cc). R1 of the rebuild: the screen scaled to whole pixels and the
// keys; the controls column, looks and the rest come in R2.

#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define WINDOW_SCREEN_W 128
#define WINDOW_SCREEN_H 64

// what the window tells its owner. called on the window's thread.
typedef struct {
    void (*key)(int n, int z);             // K1..K3: n 1..3, z 1 down, 0 up
    void (*enc)(int n, int delta);         // E1..E3: n 1..3
    void (*keyboard)(int code, int value); // a key for norns' keyboard: a linux input code
                                           // (KEY_*), value 1 down, 2 held (repeat), 0 up
    void (*close)(void);                   // the window's close button
} window_events_t;

// opens the window (title, each screen pixel as scale x scale on the display) and starts
// its thread. 0 when the window is open, -1 when it can't be (no display, SDL failed)
int window_start(const char *title, int scale, const window_events_t *events);

// closes the window and stops its thread. safe to call more than once
void window_stop(void);

// a new frame: 128x64 pixels, cairo's ARGB32 (native-endian 32-bit words), rows `stride`
// bytes apart. copied; the window shows it on its own thread
void window_frame(const uint8_t *pixels, int stride);

// keys reach norns only after this (the "input:sdl" slot)
void window_keys_enable(bool on);

#ifdef __cplusplus
}
#endif
