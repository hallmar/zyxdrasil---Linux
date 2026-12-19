// Zyxdrasil's window: norns' 128x64 screen on the left, as large as the window allows, and
// a narrow column of controls on its right (layout.h), in one of four colours (look.h).
//
// One thread of its own owns SDL: it opens the window, draws what changed, and turns the
// keyboard (keymap.h) and the mouse into the calls below. norns reaches it through its
// "screen:sdl" and "input:sdl" slots (norns_slots.cc).
//
//   mouse   click K1-K3; drag a knob (up or right turns it up; Shift finer, Ctrl faster)
//           or turn the wheel over it; over the screen the wheel turns E1, E2 or E3 by
//           its left, middle or right third. COLOR: the next colour. INPUT, PLUGIN,
//           MUTE: told to the owner (control); OUT: click or drag
//           along it, the wheel over it or MUTE, a double click for 0 dB
//           GRID, ARC: the virtual grid's and arc's windows (grid_window.h,
//           arc_window.h; a debug build only)
//   F6, F7  the virtual grid's, the virtual arc's window, open or closed (a debug build)
//   F10     the screen alone, as large as the window allows (kept for the next start)
//   F11     full screen (the screen alone)
//   F12     the next colour
// the look is kept in the home as .look, F10 as .screen-only.

#pragma once

#include <stdbool.h>
#include <stdint.h>

#include "look.h"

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
    // the audio controls: "input" (INPUT clicked), "plugin" (PLUGIN clicked), "mute",
    // "out" (OUT set to value, 0-1), "out_step" (the wheel: value steps), "out_reset"
    // (a double click on OUT), "meter" (the audio meter clicked)
    void (*control)(const char *what, double value);
    // the virtual grid and arc (grid_window.h, arc_window.h; a debug build only): a monome
    // device at path for norns, and gone again
    void (*device_plug)(const char *path, const char *name);
    void (*device_unplug)(const char *path);
} window_events_t;

// how the audio controls are, as the owner says (window_set_audio)
typedef struct {
    int input;        // INPUT_OFF, _MIC, _SYS, _PLUG (paint.h)
    bool plugin;      // a plugin is loaded
    double out_level; // OUT, 0-1
    bool muted;
} window_audio_t;

// opens the window and starts its thread. home: where .look and .screen-only are kept.
// 0 when the window is open, -1 when it can't be (no display, SDL failed)
int window_start(const char *title, const char *home, const window_events_t *events);

// closes the window and stops its thread. safe to call more than once
void window_stop(void);

// a new frame: 128x64 pixels, cairo's ARGB32 (native-endian 32-bit words), rows `stride`
// bytes apart. copied; the window shows it on its own thread
void window_frame(const uint8_t *pixels, int stride);

// keys reach norns only after this (the "input:sdl" slot)
void window_keys_enable(bool on);

// the look, from any thread. setting it draws the window again and keeps it in .look
look_t window_look(void);
void window_set_look(look_t look);

// a short message over the screen's corner for ms milliseconds (0: the usual time), from
// any thread
void window_message(const char *text, int ms);

// the audio controls as they are now, from any thread
void window_set_audio(window_audio_t audio);

// the audio meter at the column's top, from any thread (src/audio/meter.h says what the
// numbers are). a click on it calls events->control("meter", 0)
typedef struct {
    int dsp;          // the audio load in percent; -1 not known
    unsigned drops;   // dropouts
    bool dsp_high;    // shown high
    bool drop_fresh;  // a dropout just now: shown high
} window_meter_t;
void window_set_meter(window_meter_t meter);

// the virtual grid's window, from any thread: whether it is open; with open 0 or 1, it is
// closed or opened first (on the window's thread, shortly after). always false without
// the grid (debug_build.h)
bool window_grid(int open);

// the same for the virtual arc's window
bool window_arc(int open);

#ifdef __cplusplus
}
#endif
