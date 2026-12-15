// The virtual grid's window: where its keys are, and drawing them in the window's colour. Square
// keys on a dark plate, lit as the script lights them (levels 0-15); under the plate the
// size switch, 64 | 128 | 256. No SDL here: tests/window_test.c draws it into images.

#pragma once

#include <cairo.h>
#include <stdbool.h>
#include <stdint.h>

#include "layout.h"
#include "look.h"
#include "mext.h"

#ifdef __cplusplus
extern "C" {
#endif

// the grid's sizes, as monome made them
enum {
    GRID_64,  // 8 x 8
    GRID_128, // 16 x 8
    GRID_256, // 16 x 16
    GRID_SIZES,
};

// a key held by the mouse, or latched down (held without the mouse, for chords)
enum {
    GRID_HELD = 1,
    GRID_LATCHED = 2,
};

typedef struct {
    int cols, rows;
    int w, h;                // the window, in device pixels
    double pitch;            // from one key to the next
    double x0, y0;           // the first key's cell, top left
    box_t sizes[GRID_SIZES]; // the size switch
} grid_view_t;

void grid_size_keys(int size, int *cols, int *rows);
const char *grid_size_name(int size); // "64", "128", "256"

// kept as its name ("128"); anything else reads as GRID_128
int grid_size_read(const char *text);

// the window's size at the start, in the desktop's points
void grid_view_start_size(int size, int *w, int *h);

grid_view_t grid_view_fit(int size, int w, int h);

// the key at device pixel x, y (its whole cell, so a drag goes from key to key without a gap)
bool grid_view_key(const grid_view_t *v, double x, double y, int *col, int *row);

// the size under x, y on the switch; -1 for none
int grid_view_size_at(const grid_view_t *v, double x, double y);

// lights: the device's (mext.h). held: GRID_HELD / GRID_LATCHED for each key, [row][col].
// size: the switch's choice; hover: the size under the mouse, or -1
void grid_view_paint(cairo_t *cr, const grid_view_t *v, look_t look, const mext_t *lights,
                     const uint8_t held[MEXT_SIDE_MAX][MEXT_SIDE_MAX], int size, int hover);

#ifdef __cplusplus
}
#endif
