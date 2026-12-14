/*
 * device_skin.h
 *
 * the Zyxdrasil window: the screen on the left, as large as the window allows, and a narrow
 * column of quiet controls on its right: K1-K3 and E1-E3, the toggles (GRID ARC KEYS CROW,
 * MIC), the OUT level, MUTE and the look switch (NORNS | TERM). two looks, the same
 * layout and hit areas:
 *   NORNS: dark and flat, greys and one muted accent, no gradients, bevels or glow;
 *   TERM:  a terminal: the screen as phosphor (green, amber or modern), an optional glow,
 *          the column in a monospace font.
 * pure cairo, no SDL, so the drawing can be rendered to png and checked without a window
 * (linux/tests/device_skin_test.c).
 *
 * layout units: the window is SKIN_W x SKIN_H units; everything is drawn in device pixels
 * through skin_geom_t. full screen and F10 show the screen alone (skin_geom_screen).
 */

#pragma once

#include <cairo.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SKIN_W 1000
#define SKIN_H 440
#define SKIN_MARGIN 0 // the layout has its own padding

// controls: 1-3 = K1-K3, 4-6 = E1-E3, then the toggles in the column (MIC: the input, GRID
// ARC KEYS CROW: the virtual device windows, PLUGIN: the plugin's window), the OUT level and
// MUTE. (7-10 were the menu page buttons: K1 opens the menu now, as on a norns; 16 was MAIDEN)
enum {
    SKIN_NONE = 0,
    SKIN_K1 = 1,
    SKIN_K3 = 3,
    SKIN_E1 = 4,
    SKIN_E3 = 6,
    SKIN_MIC = 11,
    SKIN_GRID = 12,
    SKIN_ARC = 13,
    SKIN_KEYS = 14,
    SKIN_CROW = 15,
    SKIN_PLUG = 17, // the CLAP plugin's window (linux/rack/plugin_rack.c)
    SKIN_FADER = 18, // norns' output level
    SKIN_MUTE = 19,  // output off and back
    SKIN_LOOK_NORNS = 20, // the look switch, under MUTE
    SKIN_LOOK_TERM = 21,
};

// the look (both drawn with the same layout). the window keeps it in ~/.look
enum {
    SKIN_PALETTE_GREEN = 0,  // green phosphor
    SKIN_PALETTE_AMBER = 1,  // amber phosphor
    SKIN_PALETTE_MODERN = 2, // off-white on dark grey, a faint pixel grid, green for "on"
    SKIN_PALETTES = 3,
};

typedef struct {
    int term;      // TERM, else NORNS
    int palette;   // SKIN_PALETTE_*, TERM only
    int glow;      // TERM: the screen's pixels glow
} skin_look_t;

// what is drawn from now on (out-of-range values are clamped); NORNS until set. the window
// rebuilds its layers after a change
extern void skin_set_look(const skin_look_t *look);
extern skin_look_t skin_get_look(void);
// the default: NORNS, and for TERM green with glow
extern skin_look_t skin_look_default(void);
// "green", "amber", "modern"; and back (-1 if none)
extern const char *skin_palette_name(int palette);
extern int skin_palette_by_name(const char *name);
// the look as one line of text ("look norns palette green glow 1") and back;
// parse starts from the default and takes what it knows, so a damaged file is harmless
extern void skin_look_format(const skin_look_t *look, char *buf, size_t n);
extern skin_look_t skin_look_parse(const char *text);

// the MIC toggle: what reaches the input. on unless OFF
enum {
    SKIN_INPUT_OFF = 0,
    SKIN_INPUT_MIC = 1,    // the desktop's default input (microphone or interface)
    SKIN_INPUT_SYSTEM = 2, // every other app's sound
    SKIN_INPUT_APP = 3,    // one app's sound
    SKIN_INPUT_PLUG = 4,   // the CLAP plugin (linux/rack/plugin_rack.c)
};

typedef struct {
    int key_down[3];   // K1-K3 held
    int enc_ticks[3];  // E1-E3 turned so far, sets the tick's angle
    int hover;         // control under the mouse, SKIN_NONE if none
    int page;          // menu page shown (1-4: MIX TAPE HOME PARAMS), 0 = script
    int grid_open;     // virtual grid window open
    int arc_open;      // virtual arc window open
    int keys_open;     // virtual keyboard window open
    int crow_open;     // virtual crow window open
    int plug_open;     // the plugin's window open
    int input;         // SKIN_INPUT_*: what the input hears (the MIC toggle)
    int button_down;   // toggle held by the mouse, SKIN_NONE if none
    const char *toast; // a short message (import, input), NULL for none
    double out_level;  // the OUT level, 0-1 (the output level's place on its scale)
    int out_muted;     // MUTE is on
} skin_state_t;

typedef struct {
    int w, h;                    // canvas in device pixels
    double s;                    // device pixels per layout unit
    double ox, oy;               // layout origin in device pixels
    int oled_x, oled_y, oled_px; // oled position and pixel size (integer: crisp pixels)
    int screen_only;             // only the oled, as large as the canvas (skin_geom_screen)
} skin_geom_t;

// fit the layout into a w x h canvas
extern void skin_geom(int w, int h, skin_geom_t *g);

// screen only (full screen, F10): the oled alone, as large as a w x h canvas allows (whole
// device pixels per oled pixel), on black. nothing to hit; the wheel turns E1 / E2 / E3 in
// the left / middle / right third, the oled still takes the mouse
extern void skin_geom_screen(int w, int h, skin_geom_t *g);

// control under device pixel x/y, SKIN_NONE if none
extern int skin_hit(const skin_geom_t *g, double x, double y);

// the encoder the wheel turns at device pixel x/y: 1-3. over the screen by its thirds, as in
// screen only; over the column the nearest knob
extern int skin_nearest_enc(const skin_geom_t *g, double x, double y);

// the OUT level's value (0-1) for the pointer at device pixel x/y (a horizontal slider)
extern double skin_fader_value(const skin_geom_t *g, double x, double y);

// the oled pixel (0-127, 0-63) under device pixel x/y; false if it is not on the oled
extern int skin_oled_pixel(const skin_geom_t *g, double x, double y, int *ox, int *oy);

// background, the screen's frame, labels and dividers: everything that only changes with
// the size
extern void skin_draw_static(cairo_t *cr, const skin_geom_t *g);

// keys, knobs, toggles, the level, MUTE, the look switch and the toast
extern void skin_draw_controls(cairo_t *cr, const skin_geom_t *g, const skin_state_t *st);

// the window's pixels to draw again when oled pixels x0-x1, y0-y1 changed (TERM's glow reaches
// beyond them): a rectangle in device pixels, inside the canvas
extern void skin_oled_damage(const skin_geom_t *g, int x0, int y0, int x1, int y1, int *x, int *y, int *w, int *h);

// the oled frame: oled is a 128x64 image surface
extern void skin_draw_oled(cairo_t *cr, const skin_geom_t *g, cairo_surface_t *oled);

#ifdef __cplusplus
}
#endif
