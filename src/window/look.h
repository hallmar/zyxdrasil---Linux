// the window's look: NORNS (dark and flat, greys and one muted accent) or TERM (a terminal:
// the screen as phosphor, the controls in a monospace font). TERM comes in three palettes,
// with or without a glow round the screen's pixels. both looks share one layout (layout.h).
//
// kept in the home as one line of text (.look), for the next start:
//   look term palette amber glow 1

#pragma once

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    PALETTE_GREEN,  // green phosphor
    PALETTE_AMBER,  // amber phosphor
    PALETTE_MODERN, // off-white on dark grey, a faint grid between the pixels, green for "on"
    PALETTES,
};

typedef struct {
    bool term;   // TERM, else NORNS
    int palette; // PALETTE_*: TERM's colours
    bool glow;   // TERM: the screen's pixels glow
} look_t;

// a TERM palette's colours (r, g, b from 0 to 1)
typedef struct {
    const char *name;
    double ink[3];   // the phosphor, and the column's text
    double back[3];  // the window round the screen
    double glass[3]; // the screen
    double on[3];    // what is on
    double faint;    // labels: this much of ink
    bool grid;       // unlit pixels faintly, and a hairline between pixels
} palette_t;

// NORNS, and TERM in green with its glow
look_t look_default(void);

// a look with every value in range
look_t look_valid(look_t l);

const palette_t *look_palette(int palette);

// "green", "amber", "modern"; and back, -1 for no such palette
const char *look_palette_name(int palette);
int look_palette_find(const char *name);

// the look as a line of text, and back. reading starts from the default and takes only the
// words it knows, so a damaged file gives the default
void look_write(look_t l, char *text, size_t size);
look_t look_read(const char *text);

// what F12 and the switch's TERM do: NORNS to TERM; TERM again to its next palette
look_t look_next(look_t l, bool to_term);

#ifdef __cplusplus
}
#endif
