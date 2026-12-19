// where things are in Zyxdrasil's window. the screen on the left, as large as the window
// allows; on its right a narrow column: the audio meter (DSP, DROP), K1-K3 and E1-E3, the
// toggles, OUT, MUTE and the COLOR button. full screen and F10 show the screen alone, with
// a border round it.
//
// the layout is drawn in units, LAYOUT_W x LAYOUT_H, scaled evenly into the window and
// centred. the screen's pixels are whole device pixels, so it stays sharp at any size.
// no SDL and no cairo here: tests/window_test.c checks it on its own.

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LAYOUT_W 1000
#define LAYOUT_H 440

// what can be under the mouse
enum {
    CONTROL_NONE = 0,
    CONTROL_K1,
    CONTROL_K2,
    CONTROL_K3,
    CONTROL_E1,
    CONTROL_E2,
    CONTROL_E3,
    CONTROL_GRID,   // the virtual grid's window
    CONTROL_ARC,    // the virtual arc's window
    CONTROL_INPUT,  // what norns' input hears: MIC, SYS, PLUG or OFF
    CONTROL_PLUGIN, // the CLAP plugin's window
    CONTROL_OUT,    // the output level, a slider
    CONTROL_MUTE,
    CONTROL_COLOR, // the next colour (look.h)
    CONTROL_METER, // the audio meter: DROP back to 0
    CONTROLS,
};
typedef int control_t; // CONTROL_*

// a rectangle in device pixels
typedef struct {
    int x, y, w, h;
} box_t;

typedef struct {
    int w, h;         // the window, in device pixels
    double unit;      // device pixels per layout unit
    double x0, y0;    // where the layout's 0,0 is, in device pixels
    bool screen_only; // the screen alone (full screen, F10)
    int pixel;        // device pixels per screen pixel (a whole number, at least 1)
    int sx, sy;       // the screen's top left, in device pixels
    box_t glass;      // the screen's area round it
    box_t column;     // the controls (empty in screen only)
    bool devices;     // GRID and ARC are in the column (a debug build: window.h); without
                      // them INPUT and PLUGIN take the middle of their space. false from
                      // layout_fit: the window sets it
} layout_t;

// the layout for a window of w x h device pixels
layout_t layout_fit(int w, int h, bool screen_only);

// the control at device pixel x, y; CONTROL_NONE for none
control_t layout_hit(const layout_t *l, double x, double y);

// the encoder (1-3) the mouse wheel turns at x, y, when it is over no control: over the
// screen its left, middle or right third; over the column the nearest knob
int layout_wheel_encoder(const layout_t *l, double x, double y);

// the output level (0-1) for the mouse at x on the OUT slider
double layout_out_value(const layout_t *l, double x);

// --- for drawing (paint.c), in units ---

typedef struct {
    double x, y;
} point_t;

typedef struct {
    double x, y, w, h;
} rect_t;

// toggle i (0 GRID, 1 ARC, 2 INPUT, 3 PLUGIN): where it is, in units; false when it isn't
// in the column (GRID and ARC without l->devices)
bool layout_toggle(const layout_t *l, int i, rect_t *r);

extern const rect_t LAYOUT_GLASS;     // the screen's area
extern const point_t LAYOUT_KEY[3];   // K1-K3, centres
extern const point_t LAYOUT_KNOB[3];  // E1-E3, centres
extern const double LAYOUT_KEY_R, LAYOUT_KNOB_R;
extern const rect_t LAYOUT_TOGGLE[4]; // GRID ARC INPUT PLUGIN, with the devices (layout_toggle)
extern const double LAYOUT_RULE_Y[2]; // the lines between the groups
extern const double LAYOUT_OUT_X0, LAYOUT_OUT_X1, LAYOUT_OUT_Y;
extern const rect_t LAYOUT_MUTE;
extern const rect_t LAYOUT_COLOR;
extern const rect_t LAYOUT_METER;
extern const double LAYOUT_COLUMN_X, LAYOUT_COLUMN_W;

#ifdef __cplusplus
}
#endif
