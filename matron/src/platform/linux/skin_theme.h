/*
 * skin_theme.h
 *
 * the one look of the virtual device windows (grid, arc, keyboard, crow): dark and flat,
 * near black, no gradients, bevels or glow, one amber accent. the main window has its own
 * palette of the same kind (device_skin.c).
 */

#pragma once

#include <cairo.h>

#ifdef __cplusplus
extern "C" {
#endif

// the dark flat palette, 0xrrggbb
#define FLAT_BG 0x0c0c0d      // around the box
#define FLAT_BODY 0x151517    // the box, plate, keyboard body
#define FLAT_FACE 0x212124    // keys, knobs, buttons
#define FLAT_FACE_UP 0x2a2a2e // the same under the mouse
#define FLAT_FACE_DOWN 0x323237
#define FLAT_LINE 0x2e2e33   // outlines, scale marks, dark leds
#define FLAT_TEXT 0xd4d6d9   // lit labels, values
#define FLAT_SOFT 0x9a9da3   // unlit button labels
#define FLAT_DIM 0x6e7177    // labels
#define FLAT_ACCENT 0xffb04a // lit: leds, level, held keys

extern void flat_rgb(cairo_t *cr, unsigned rgb, double a);

// the colour l (0-1) of the way from rgb a to rgb b
extern void flat_mix(cairo_t *cr, unsigned a, unsigned b, double l);

#ifdef __cplusplus
}
#endif
