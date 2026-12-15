// the window's look: a terminal's (the screen as a lit display, the controls in a
// monospace font) in one of four colours: white, orange, green or blue. the COLOR button,
// F12 and SYSTEM > LOOK change it.
//
// kept in the home as one line of text (.look), for the next start:
//   color orange

#pragma once

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    COLOR_WHITE,
    COLOR_ORANGE,
    COLOR_GREEN,
    COLOR_BLUE,
    COLORS,
};

typedef struct {
    int color; // COLOR_*
} look_t;

// a colour's shades (r, g, b from 0 to 1)
typedef struct {
    const char *name;
    double ink[3];   // the screen's pixels, and the column's text
    double back[3];  // the window round the screen
    double glass[3]; // the screen
    double on[3];    // what is on
    double faint;    // labels: this much of ink
} palette_t;

// white
look_t look_default(void);

// a look with every value in range
look_t look_valid(look_t l);

const palette_t *look_palette(int color);

// "white", "orange", "green", "blue"; and back, -1 for no such colour
const char *look_color_name(int color);
int look_color_find(const char *name);

// the look as a line of text, and back. reading starts from the default and takes only the
// words it knows, so a damaged file gives the default. a .look from before (NORNS / TERM
// and a palette) reads as the nearest colour: NORNS white, TERM's amber orange, its green
// green, its modern white
void look_write(look_t l, char *text, size_t size);
look_t look_read(const char *text);

// what the COLOR button and F12 do: the next colour, after blue white again
look_t look_next(look_t l);

#ifdef __cplusplus
}
#endif
