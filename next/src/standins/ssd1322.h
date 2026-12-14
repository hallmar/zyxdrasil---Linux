// Zyxdrasil for Linux: stand-in for norns' hardware/screen/ssd1322.h.
//
// On a norns this header drives the OLED chip over SPI and GPIO (it includes arm_neon.h,
// gpiod.h and spidev). A computer has no such chip: its screen is the window
// (src/window), which norns reaches through its "screen:sdl" slot. main.cc and screen.cc
// still call these functions, so they are kept, with the same names and arguments, and do
// nothing (ssd1322.cc next to this file).
//
// linux/build.sh copies this file over the original in the build's copy of norns; the
// submodule third-party/norns is never changed.

#pragma once

#include <cairo.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define SSD1322_PIXEL_WIDTH 128
#define SSD1322_PIXEL_HEIGHT 64

typedef enum {
    SSD1322_DISPLAY_MODE_ALL_OFF = 0,
    SSD1322_DISPLAY_MODE_ALL_ON,
    SSD1322_DISPLAY_MODE_NORMAL,
    SSD1322_DISPLAY_MODE_INVERT,
} ssd1322_display_mode_t;

void ssd1322_init();
void ssd1322_deinit();
void ssd1322_refresh();
void ssd1322_update(cairo_surface_t *surface, bool should_translate_color);
void ssd1322_set_brightness(uint8_t b);
void ssd1322_set_contrast(uint8_t c);
void ssd1322_set_display_mode(ssd1322_display_mode_t);
void ssd1322_set_gamma(double g);
void ssd1322_set_refresh_rate(uint8_t hz);
uint8_t *ssd1322_resize_buffer(size_t);
