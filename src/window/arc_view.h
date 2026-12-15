// The virtual arc's window (a debug build only): four knobs in a row, each in its ring of
// 64 lights, lit as the script lights them (levels 0-15; light 0 at the top, clockwise).
// No SDL here: tests/arc_view_test.c draws it into images.

#pragma once

#include <cairo.h>
#include <stdbool.h>

#include "look.h"
#include "mext.h"

#ifdef __cplusplus
extern "C" {
#endif

#define ARC_KNOBS 4 // an arc 4

typedef struct {
    int w, h;      // the window, in device pixels
    double cell;   // one knob and its ring take a square this wide
    double x0, y0; // the first square's top left
} arc_view_t;

// the window's size at the start, in the desktop's points
void arc_view_start_size(int *w, int *h);

arc_view_t arc_view_fit(int w, int h);

// a knob's middle
void arc_view_centre(const arc_view_t *v, int ring, double *x, double *y);

// the knob (its ring included) at x, y; -1 for none
int arc_view_ring_at(const arc_view_t *v, double x, double y);

// lights: the device's (mext.h). turns: how far each knob has turned, in whole turns (its
// mark shows it). pushed: bit n, knob n is held down
void arc_view_paint(cairo_t *cr, const arc_view_t *v, look_t look, const mext_t *lights,
                    const double turns[ARC_KNOBS], int pushed);

#ifdef __cplusplus
}
#endif
