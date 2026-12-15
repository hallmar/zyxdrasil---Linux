// drawing Zyxdrasil's window: see paint.h.

#include "paint.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

// --- NORNS: greys and one muted accent ----------------------------------------------------

enum {
    GREY_BACK = 0x111214,   // the window
    GREY_RULE = 0x222327,   // the screen's hairline, the lines between groups
    GREY_LINE = 0x3c3e43,   // outlines, the slider's track
    GREY_LINE_UP = 0x5c5f65, // outlines under the mouse
    GREY_LABEL = 0x55585e,  // names
    GREY_OFF = 0x80838a,    // a toggle that is off
    GREY_ON = 0xc8cbd0,     // a toggle that is on
    ACCENT = 0xa98a5c,      // held keys, the level, the "on" line
};

static void grey(cairo_t *cr, unsigned rgb, double alpha) {
    cairo_set_source_rgba(cr, (rgb >> 16 & 0xff) / 255.0, (rgb >> 8 & 0xff) / 255.0, (rgb & 0xff) / 255.0, alpha);
}

static void colour(cairo_t *cr, const double c[3], double alpha) {
    cairo_set_source_rgba(cr, c[0], c[1], c[2], alpha);
}

// --- text --------------------------------------------------------------------------------

typedef enum { LEFT, CENTRE } align_t;

// the two typefaces: NORNS' and TERM's (monospace)
static const char *const FAMILY[2] = {"sans-serif", "DejaVu Sans Mono"};
static const cairo_font_weight_t WEIGHT[2] = {CAIRO_FONT_WEIGHT_NORMAL, CAIRO_FONT_WEIGHT_BOLD};

static void face(cairo_t *cr, bool mono, double size, bool bold) {
    cairo_select_font_face(cr, FAMILY[mono], CAIRO_FONT_SLANT_NORMAL, WEIGHT[bold]);
    cairo_set_font_size(cr, size);
}

// how far a string reaches along its line
static double advance(cairo_t *cr, const char *s) {
    cairo_text_extents_t ext;
    cairo_text_extents(cr, s, &ext);
    return ext.x_advance;
}

// half the height of a capital (the window's words are all capitals)
static double half_capital(cairo_t *cr) {
    cairo_text_extents_t ext;
    cairo_text_extents(cr, "H", &ext);
    return -ext.y_bearing / 2;
}

// words with their middle on y, from x or round it; how wide they are
static double words(cairo_t *cr, double x, double y, const char *s, align_t align) {
    double width = advance(cr, s);
    cairo_move_to(cr, align == CENTRE ? x - width / 2 : x, y + half_capital(cr));
    cairo_show_text(cr, s);
    return width;
}

// --- shapes ------------------------------------------------------------------------------

static void round_box(cairo_t *cr, double x, double y, double w, double h, double r) {
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + r, y + r, r, M_PI, 1.5 * M_PI);
    cairo_arc(cr, x + w - r, y + r, r, 1.5 * M_PI, 2 * M_PI);
    cairo_arc(cr, x + w - r, y + h - r, r, 0, 0.5 * M_PI);
    cairo_arc(cr, x + r, y + h - r, r, 0.5 * M_PI, M_PI);
    cairo_close_path(cr);
}

static void ring(cairo_t *cr, point_t c, double r) {
    cairo_new_sub_path(cr);
    cairo_arc(cr, c.x, c.y, r, 0, 2 * M_PI);
}

// from here on, draw in layout units
static void units(cairo_t *cr, const layout_t *l) {
    cairo_translate(cr, l->x0, l->y0);
    cairo_scale(cr, l->unit, l->unit);
}

static void clip_box(cairo_t *cr, box_t b) {
    cairo_rectangle(cr, b.x, b.y, b.w, b.h);
    cairo_clip(cr);
}

static const char *const INPUT_NAME[INPUTS] = {"OFF", "MIC", "SYS", "PLUG"};
static const char *const TOGGLE_NAME[4] = {"GRID", "ARC", NULL, "PLUGIN"};

static bool toggle_on(const panel_t *p, int i) {
    switch (i) {
    case 0: return p->grid_open;
    case 1: return p->arc_open;
    case 2: return p->input != INPUT_OFF;
    default: return p->plugin_open;
    }
}

static const char *toggle_name(const panel_t *p, int i) {
    if (i == 2) {
        return INPUT_NAME[p->input >= 0 && p->input < INPUTS ? p->input : INPUT_OFF];
    }
    return TOGGLE_NAME[i];
}

static double level_of(const panel_t *p) {
    return p->out_level < 0 ? 0 : p->out_level > 1 ? 1 : p->out_level;
}

// --- the look switch, in both looks ------------------------------------------------------

static void paint_switch(cairo_t *cr, look_t look, const panel_t *p) {
    static const double norns_ink[3] = {0.78, 0.80, 0.82}, norns_paper[3] = {0.07, 0.07, 0.08};
    const palette_t *pal = look_palette(look.palette);
    const double *ink = look.term ? pal->ink : norns_ink, *paper = look.term ? pal->glass : norns_paper;
    double faint = look.term ? pal->faint + 0.2 : 0.55;
    face(cr, look.term, 10, true);
    for (int i = 0; i < 2; i++) {
        rect_t r = LAYOUT_SWITCH[i];
        bool chosen = (i == 1) == look.term;
        bool up = p->hover == CONTROL_NORNS + i || p->pressed == CONTROL_NORNS + i;
        cairo_rectangle(cr, r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1);
        if (chosen) {
            colour(cr, ink, up ? 1 : 0.9);
            cairo_fill(cr);
            colour(cr, paper, 1);
        } else {
            colour(cr, ink, up ? 0.6 : 0.3);
            cairo_set_line_width(cr, 1);
            cairo_stroke(cr);
            colour(cr, ink, up ? 1 : faint);
        }
        words(cr, r.x + r.w / 2, r.y + r.h / 2, i ? "TERM" : "NORNS", CENTRE);
    }
}

// --- NORNS ---------------------------------------------------------------------------------

static void norns_labels(cairo_t *cr) {
    face(cr, false, 9, false);
    grey(cr, GREY_LABEL, 1);
    char name[3] = "K1";
    for (int i = 0; i < 3; i++) {
        name[0] = 'K';
        name[1] = (char)('1' + i);
        words(cr, LAYOUT_KEY[i].x, LAYOUT_KEY[i].y + LAYOUT_KEY_R + 11, name, CENTRE);
        name[0] = 'E';
        words(cr, LAYOUT_KNOB[i].x, LAYOUT_KNOB[i].y + LAYOUT_KNOB_R + 11, name, CENTRE);
    }
    words(cr, LAYOUT_COLUMN_X + 16, LAYOUT_OUT_Y, "OUT", CENTRE);
    grey(cr, GREY_RULE, 1);
    for (int i = 0; i < 2; i++) {
        cairo_rectangle(cr, LAYOUT_COLUMN_X + 4, LAYOUT_RULE_Y[i], LAYOUT_COLUMN_W - 8, 1);
    }
    cairo_fill(cr);
}

// a word that switches something: brighter when on, with a short accent line under it
static void norns_toggle(cairo_t *cr, rect_t r, const char *name, bool on, bool up, bool pressed) {
    if (up || pressed) {
        round_box(cr, r.x, r.y, r.w, r.h, 4);
        cairo_set_source_rgba(cr, 1, 1, 1, pressed ? 0.07 : 0.035);
        cairo_fill(cr);
    }
    face(cr, false, 10, true);
    grey(cr, on || up ? GREY_ON : GREY_OFF, 1);
    double w = words(cr, r.x + r.w / 2, r.y + r.h / 2 - 1, name, CENTRE);
    if (on) {
        grey(cr, ACCENT, 1);
        cairo_rectangle(cr, r.x + (r.w - w) / 2, r.y + r.h - 4, w, 1.5);
        cairo_fill(cr);
    }
}

static void norns_controls(cairo_t *cr, const layout_t *l, const panel_t *p) {
    for (int i = 0; i < 3; i++) {
        // a key: an outline, filled while held
        bool up = p->hover == CONTROL_K1 + i;
        ring(cr, LAYOUT_KEY[i], LAYOUT_KEY_R);
        if (p->key_down[i]) {
            grey(cr, ACCENT, 1);
            cairo_fill(cr);
        } else {
            grey(cr, up ? GREY_LINE_UP : GREY_LINE, 1);
            cairo_set_line_width(cr, 1.2);
            cairo_stroke(cr);
        }
        // a knob: an outline, and a pointer that turns 1/32 of the way round each step
        up = p->hover == CONTROL_E1 + i || p->pressed == CONTROL_E1 + i;
        point_t c = LAYOUT_KNOB[i];
        ring(cr, c, LAYOUT_KNOB_R);
        grey(cr, up ? GREY_LINE_UP : GREY_LINE, 1);
        cairo_set_line_width(cr, 1.2);
        cairo_stroke(cr);
        double a = 2 * M_PI * (p->knob_turns[i] % 32) / 32 - M_PI / 2;
        cairo_move_to(cr, c.x + cos(a) * LAYOUT_KNOB_R * 0.35, c.y + sin(a) * LAYOUT_KNOB_R * 0.35);
        cairo_line_to(cr, c.x + cos(a) * LAYOUT_KNOB_R * 0.78, c.y + sin(a) * LAYOUT_KNOB_R * 0.78);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
        cairo_set_line_width(cr, 1.6);
        grey(cr, up ? GREY_ON : GREY_OFF, 1);
        cairo_stroke(cr);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
    }
    for (int i = 0; i < 4; i++) {
        rect_t r;
        if (layout_toggle(l, i, &r)) {
            norns_toggle(cr, r, toggle_name(p, i), toggle_on(p, i), p->hover == CONTROL_GRID + i,
                         p->pressed == CONTROL_GRID + i);
        }
    }

    // OUT: a thin track, lit up to the level (not while muted), and a small cap
    double x = LAYOUT_OUT_X0 + level_of(p) * (LAYOUT_OUT_X1 - LAYOUT_OUT_X0);
    bool up = p->hover == CONTROL_OUT || p->pressed == CONTROL_OUT;
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_set_line_width(cr, 2);
    grey(cr, GREY_LINE, 1);
    cairo_move_to(cr, LAYOUT_OUT_X0, LAYOUT_OUT_Y);
    cairo_line_to(cr, LAYOUT_OUT_X1, LAYOUT_OUT_Y);
    cairo_stroke(cr);
    if (!p->muted && x > LAYOUT_OUT_X0) {
        grey(cr, ACCENT, 0.9);
        cairo_move_to(cr, LAYOUT_OUT_X0, LAYOUT_OUT_Y);
        cairo_line_to(cr, x, LAYOUT_OUT_Y);
        cairo_stroke(cr);
    }
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
    ring(cr, (point_t){x, LAYOUT_OUT_Y}, up ? 5.5 : 4.5);
    grey(cr, up ? GREY_ON : GREY_OFF, 1);
    cairo_fill(cr);

    norns_toggle(cr, LAYOUT_MUTE, "MUTE", p->muted, p->hover == CONTROL_MUTE, p->pressed == CONTROL_MUTE);
}

// --- TERM ------------------------------------------------------------------------------------

static void term_labels(cairo_t *cr, const palette_t *pal) {
    face(cr, true, 10, false);
    colour(cr, pal->ink, pal->faint);
    char name[3] = "E1";
    for (int i = 0; i < 3; i++) {
        name[1] = (char)('1' + i);
        words(cr, LAYOUT_KNOB[i].x, LAYOUT_KNOB[i].y + 20, name, CENTRE);
    }
    words(cr, LAYOUT_COLUMN_X, LAYOUT_OUT_Y, "OUT", LEFT);
    // the lines between groups, dashed
    for (int i = 0; i < 2; i++) {
        for (double x = LAYOUT_COLUMN_X; x < LAYOUT_COLUMN_X + LAYOUT_COLUMN_W; x += 6) {
            cairo_rectangle(cr, x, LAYOUT_RULE_Y[i], 3, 1);
        }
    }
    colour(cr, pal->ink, 0.22);
    cairo_fill(cr);
}

// a line of text that switches something: bold in the "on" colour when on
static void term_toggle(cairo_t *cr, const palette_t *pal, double x, double y, const char *s, bool on, bool up) {
    face(cr, true, 11, on);
    colour(cr, on ? pal->on : pal->ink, on || up ? 1 : pal->faint + 0.2);
    words(cr, x, y, s, LEFT);
}

static void term_controls(cairo_t *cr, const layout_t *l, const palette_t *pal, const panel_t *p) {
    for (int i = 0; i < 3; i++) {
        // a key: a box with its name, inverted while held
        bool up = p->hover == CONTROL_K1 + i;
        point_t c = LAYOUT_KEY[i];
        char name[3] = {'K', (char)('1' + i), 0};
        cairo_rectangle(cr, c.x - 17.5, c.y - 11.5, 35, 23);
        if (p->key_down[i]) {
            colour(cr, pal->on, 1);
            cairo_fill(cr);
            colour(cr, pal->glass, 1);
        } else {
            colour(cr, pal->ink, up ? 0.9 : 0.55);
            cairo_set_line_width(cr, 1);
            cairo_stroke(cr);
            colour(cr, pal->ink, up ? 1 : 0.9);
        }
        face(cr, true, 12, true);
        words(cr, c.x, c.y, name, CENTRE);

        // a knob: a ring of 12 dots, and a pointer that turns 1/24 of the way each step
        up = p->hover == CONTROL_E1 + i || p->pressed == CONTROL_E1 + i;
        c = (point_t){LAYOUT_KNOB[i].x, LAYOUT_KNOB[i].y - 4};
        for (int d = 0; d < 12; d++) {
            double a = 2 * M_PI * d / 12;
            cairo_rectangle(cr, c.x + sin(a) * 14 - 1.5, c.y - cos(a) * 14 - 1.5, 3, 3);
        }
        colour(cr, pal->ink, up ? 0.5 : 0.28);
        cairo_fill(cr);
        double a = 2 * M_PI * (p->knob_turns[i] % 24) / 24;
        colour(cr, pal->ink, 1);
        cairo_move_to(cr, c.x, c.y);
        cairo_line_to(cr, c.x + sin(a) * 9, c.y - cos(a) * 9);
        cairo_set_line_width(cr, 2);
        cairo_stroke(cr);
        cairo_rectangle(cr, c.x + sin(a) * 14 - 2.5, c.y - cos(a) * 14 - 2.5, 5, 5);
        cairo_fill(cr);
    }

    char s[24];
    for (int i = 0; i < 4; i++) {
        rect_t r;
        if (!layout_toggle(l, i, &r)) {
            continue;
        }
        bool on = toggle_on(p, i), up = p->hover == CONTROL_GRID + i || p->pressed == CONTROL_GRID + i;
        if (i == 2) {
            snprintf(s, sizeof s, "IN:%s", toggle_name(p, i));
        } else {
            snprintf(s, sizeof s, "[%c] %s", on ? 'x' : ' ', toggle_name(p, i));
        }
        term_toggle(cr, pal, r.x, r.y + r.h / 2, s, on, up);
    }

    // OUT: a bar of 11 cells, lit up to the level (none while muted)
    int lit = (int)lround(level_of(p) * 11);
    bool up = p->hover == CONTROL_OUT || p->pressed == CONTROL_OUT;
    for (int i = 0; i < 11; i++) {
        cairo_rectangle(cr, 874 + i * 9, LAYOUT_OUT_Y - 6, 7, 12);
        colour(cr, pal->ink, p->muted ? 0.12 : i < lit ? 0.95 : up ? 0.24 : 0.14);
        cairo_fill(cr);
    }
    term_toggle(cr, pal, 884, LAYOUT_MUTE.y + LAYOUT_MUTE.h / 2, p->muted ? "[x] MUTE" : "[ ] MUTE", p->muted,
                p->hover == CONTROL_MUTE || p->pressed == CONTROL_MUTE);
}

// --- the window and the column --------------------------------------------------------------

void paint_window(cairo_t *cr, const layout_t *l, look_t look) {
    const palette_t *pal = look_palette(look.palette);
    cairo_save(cr);
    if (look.term) {
        colour(cr, l->screen_only ? pal->glass : pal->back, 1);
    } else {
        grey(cr, l->screen_only ? 0x000000 : GREY_BACK, 1);
    }
    cairo_paint(cr);
    if (!l->screen_only) {
        // the screen's hairline
        box_t g = l->glass;
        if (look.term) {
            cairo_rectangle(cr, g.x + 0.5, g.y + 0.5, g.w - 1, g.h - 1);
            colour(cr, pal->ink, 0.14);
        } else {
            round_box(cr, g.x + 0.5, g.y + 0.5, g.w - 1, g.h - 1, 4 * l->unit);
            grey(cr, GREY_RULE, 1);
        }
        cairo_set_line_width(cr, 1);
        cairo_stroke(cr);
    }
    cairo_restore(cr);
}

void paint_column(cairo_t *cr, const layout_t *l, look_t look, const panel_t *p) {
    if (l->screen_only || l->column.w <= 0) {
        return;
    }
    const palette_t *pal = look_palette(look.palette);
    cairo_save(cr);
    clip_box(cr, l->column);
    if (look.term) {
        colour(cr, pal->back, 1);
    } else {
        grey(cr, GREY_BACK, 1);
    }
    cairo_paint(cr);
    units(cr, l);
    if (look.term) {
        term_labels(cr, pal);
        term_controls(cr, l, pal, p);
    } else {
        norns_labels(cr);
        norns_controls(cr, l, p);
    }
    paint_switch(cr, look, p);
    cairo_restore(cr);
}

// --- the screen ------------------------------------------------------------------------------

// TERM's glow: the lit pixels blurred (a gaussian, sigma 1.6 screen pixels), on a grid of
// screen pixels with room round the edges, then scaled up smoothly under the pixels
#define GLOW_REACH 4
#define GLOW_W (128 + 2 * GLOW_REACH)
#define GLOW_H (64 + 2 * GLOW_REACH)
#define GLOW_SIGMA 1.6
#define GLOW_GAIN 2.4      // a lit area's glow, before its strength
#define GLOW_STRENGTH 0.3  // how strong the glow is at most

static cairo_surface_t *phosphor_surface(const uint8_t *frame, const palette_t *pal) {
    static cairo_surface_t *s = NULL;
    if (s == NULL) {
        s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 128, 64);
    }
    cairo_surface_flush(s);
    uint8_t *out = cairo_image_surface_get_data(s);
    int stride = cairo_image_surface_get_stride(s);
    // unlit pixels: nothing, or (modern) a faint trace, so the grid shows
    double unlit = pal->grid ? 0.035 : 0;
    for (int y = 0; y < 64; y++) {
        const uint32_t *in = (const uint32_t *)(frame + y * 512);
        uint32_t *o = (uint32_t *)(out + y * stride);
        for (int x = 0; x < 128; x++) {
            // norns draws in grey: its red is its level
            double a = pow(((in[x] >> 16) & 0xff) / 255.0, 0.8);
            a = a > unlit ? a : unlit;
            unsigned A = (unsigned)lround(a * 255);
            o[x] = A << 24 | (unsigned)lround(pal->ink[0] * A) << 16 | (unsigned)lround(pal->ink[1] * A) << 8 |
                   (unsigned)lround(pal->ink[2] * A);
        }
    }
    cairo_surface_mark_dirty(s);
    return s;
}

static cairo_surface_t *glow_surface(const uint8_t *frame, const palette_t *pal) {
    static cairo_surface_t *s = NULL;
    static float kernel[2 * GLOW_REACH + 1];
    static float lit[GLOW_H][GLOW_W], across[GLOW_H][GLOW_W];
    if (s == NULL) {
        s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, GLOW_W, GLOW_H);
        float sum = 0;
        for (int k = -GLOW_REACH; k <= GLOW_REACH; k++) {
            kernel[k + GLOW_REACH] = (float)exp(-k * k / (2 * GLOW_SIGMA * GLOW_SIGMA));
            sum += kernel[k + GLOW_REACH];
        }
        for (int k = 0; k <= 2 * GLOW_REACH; k++) {
            kernel[k] /= sum;
        }
    }
    for (int y = 0; y < 64; y++) {
        const uint32_t *in = (const uint32_t *)(frame + y * 512);
        for (int x = 0; x < 128; x++) {
            lit[y + GLOW_REACH][x + GLOW_REACH] = ((in[x] >> 16) & 0xff) / 255.0f;
        }
    }
    // along the rows, then down the columns
    for (int y = GLOW_REACH; y < 64 + GLOW_REACH; y++) {
        for (int x = 0; x < GLOW_W; x++) {
            float v = 0;
            for (int k = -GLOW_REACH; k <= GLOW_REACH; k++) {
                int xx = x + k;
                if (xx >= 0 && xx < GLOW_W) {
                    v += kernel[k + GLOW_REACH] * lit[y][xx];
                }
            }
            across[y][x] = v;
        }
    }
    cairo_surface_flush(s);
    uint8_t *out = cairo_image_surface_get_data(s);
    int stride = cairo_image_surface_get_stride(s);
    for (int y = 0; y < GLOW_H; y++) {
        uint32_t *o = (uint32_t *)(out + y * stride);
        for (int x = 0; x < GLOW_W; x++) {
            float v = 0;
            for (int k = -GLOW_REACH; k <= GLOW_REACH; k++) {
                int yy = y + k;
                // only the rows with lit pixels in them have a value across
                if (yy >= GLOW_REACH && yy < 64 + GLOW_REACH) {
                    v += kernel[k + GLOW_REACH] * across[yy][x];
                }
            }
            double a = v * GLOW_GAIN;
            a = (a > 1 ? 1 : a) * GLOW_STRENGTH;
            unsigned A = (unsigned)lround(a * 255);
            o[x] = A << 24 | (unsigned)lround(pal->ink[0] * A) << 16 | (unsigned)lround(pal->ink[1] * A) << 8 |
                   (unsigned)lround(pal->ink[2] * A);
        }
    }
    cairo_surface_mark_dirty(s);
    return s;
}

// a surface over a frame's pixels, for drawing them
static cairo_surface_t *frame_surface(const uint8_t *frame) {
    return cairo_image_surface_create_for_data((unsigned char *)frame, CAIRO_FORMAT_RGB24, 128, 64, 512);
}

static void draw_pixels(cairo_t *cr, const layout_t *l, cairo_surface_t *s, double at, cairo_filter_t filter) {
    cairo_save(cr);
    cairo_translate(cr, l->sx - at * l->pixel, l->sy - at * l->pixel);
    cairo_scale(cr, l->pixel, l->pixel);
    cairo_set_source_surface(cr, s, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), filter);
    cairo_pattern_set_extend(cairo_get_source(cr), CAIRO_EXTEND_PAD);
    cairo_rectangle(cr, 0, 0, cairo_image_surface_get_width(s), cairo_image_surface_get_height(s));
    cairo_fill(cr);
    cairo_restore(cr);
}

// a message at the screen's bottom right
static void paint_message(cairo_t *cr, const layout_t *l, look_t look, const char *text) {
    const palette_t *pal = look_palette(look.palette);
    cairo_save(cr);
    units(cr, l);
    // the glass's bottom right, in units
    double right = (l->glass.x + l->glass.w - l->x0) / l->unit, bottom = (l->glass.y + l->glass.h - l->y0) / l->unit;
    double glass_w = l->glass.w / l->unit;
    double margin = look.term ? 14 : 12, h = look.term ? 24 : 30, pad = look.term ? 12 : 14;
    face(cr, look.term, 13, true);
    double w = advance(cr, text) + 2 * pad;
    if (w > glass_w - 2 * margin) {
        w = glass_w - 2 * margin;
    }
    double x = right - margin - w, y = bottom - margin - h;
    if (look.term) {
        // an inverted box
        cairo_rectangle(cr, x, y, w, h);
        colour(cr, pal->ink, 0.92);
    } else {
        // a dark pill
        round_box(cr, x, y, w, h, h / 2);
        grey(cr, 0x1c1d20, 0.94);
    }
    cairo_fill(cr);
    cairo_rectangle(cr, x + pad - 4, y, w - 2 * pad + 8, h);
    cairo_clip(cr);
    if (look.term) {
        colour(cr, pal->glass, 1);
    } else {
        grey(cr, GREY_ON, 1);
    }
    words(cr, x + pad, y + h / 2, text, LEFT);
    cairo_restore(cr);
}

void paint_screen(cairo_t *cr, const layout_t *l, look_t look, const uint8_t *frame, const char *message) {
    const palette_t *pal = look_palette(look.palette);
    box_t g = l->glass;
    cairo_save(cr);
    // inside the hairline
    if (l->screen_only) {
        clip_box(cr, g);
    } else if (look.term) {
        clip_box(cr, (box_t){g.x + 1, g.y + 1, g.w - 2, g.h - 2});
    } else {
        round_box(cr, g.x + 1, g.y + 1, g.w - 2, g.h - 2, 4 * l->unit - 1);
        cairo_clip(cr);
    }

    if (!look.term) {
        cairo_set_source_rgb(cr, 0, 0, 0);
        cairo_paint(cr);
        cairo_surface_t *s = frame_surface(frame);
        draw_pixels(cr, l, s, 0, CAIRO_FILTER_NEAREST);
        cairo_surface_destroy(s);
    } else {
        colour(cr, pal->glass, 1);
        cairo_paint(cr);
        if (look.glow) {
            draw_pixels(cr, l, glow_surface(frame, pal), GLOW_REACH, CAIRO_FILTER_BILINEAR);
        }
        draw_pixels(cr, l, phosphor_surface(frame, pal), 0, CAIRO_FILTER_NEAREST);
        if (pal->grid && l->pixel >= 4) {
            // a hairline between pixels, in the glass's colour
            for (int i = 1; i < 128; i++) {
                cairo_rectangle(cr, l->sx + i * l->pixel - 1, l->sy, 1, 64 * l->pixel);
            }
            for (int i = 1; i < 64; i++) {
                cairo_rectangle(cr, l->sx, l->sy + i * l->pixel - 1, 128 * l->pixel, 1);
            }
            colour(cr, pal->glass, 1);
            cairo_fill(cr);
        }
    }
    if (message != NULL && message[0] != '\0') {
        paint_message(cr, l, look, message);
    }
    cairo_restore(cr);
}
