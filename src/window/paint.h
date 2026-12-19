// drawing Zyxdrasil's window with cairo, in its colour (look.h), where layout.h puts
// things. in three parts, so the window draws again only what changed:
//   paint_window  everything round the screen and the column (after a resize, a new colour)
//   paint_column  the controls
//   paint_screen  norns' screen, and a message over it
// no SDL here: tests/window_test.c draws into images.

#pragma once

#include <cairo.h>
#include <stdbool.h>
#include <stdint.h>

#include "layout.h"
#include "look.h"

#ifdef __cplusplus
extern "C" {
#endif

// what norns' input hears (the INPUT toggle)
enum {
    INPUT_OFF,
    INPUT_MIC,  // the desktop's default input
    INPUT_SYS,  // every other program's sound
    INPUT_PLUG, // the CLAP plugin
    INPUTS,
};

// what the column shows
typedef struct {
    bool key_down[3];  // K1-K3 held
    int knob_turns[3]; // E1-E3: steps turned so far (sets the knob's pointer)
    control_t hover;   // under the mouse
    control_t pressed; // held by the mouse
    bool grid_open, arc_open, plugin_open;
    int input;         // INPUT_*
    double out_level;  // the OUT slider, 0-1
    bool muted;
    // the audio meter (src/audio/meter.h): DSP in percent (-1: not known, "--"), DROP;
    // each shown high when it says so
    int dsp;
    unsigned drops;
    bool dsp_high, drop_fresh;
} panel_t;

void paint_window(cairo_t *cr, const layout_t *l, look_t look);
void paint_column(cairo_t *cr, const layout_t *l, look_t look, const panel_t *p);

// frame: norns' 128x64 screen, cairo ARGB32 rows of 512 bytes. message: NULL for none.
// draws inside l->glass only
void paint_screen(cairo_t *cr, const layout_t *l, look_t look, const uint8_t *frame, const char *message);

#ifdef __cplusplus
}
#endif
