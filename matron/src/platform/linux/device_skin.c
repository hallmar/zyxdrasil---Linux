/*
 * device_skin.c: see device_skin.h
 */

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "device_skin.h"

typedef struct {
    double x, y;
} pt_t;

// --- the layout, in units ---------------------------------------------------------------

// the screen: 2:1, left
static const double scr_x = 20, scr_y = 20, scr_w = 800, scr_h = 400;

// the column on the right
static const double col_x = 846, col_w = 128;

// K1-K3 and E1-E3: one row each, the key left, the knob right
static const pt_t key_pos[3] = {{872, 50}, {872, 110}, {872, 170}};
static const pt_t enc_pos[3] = {{944, 50}, {944, 110}, {944, 170}};
static const double key_r = 12, enc_r = 18;

// the toggles: two columns, three rows, text only
typedef struct {
    int id;
    double x, y;
    const char *label;
} toggle_t;
static const double tog_w = 60, tog_h = 22;
static const toggle_t toggles[] = {
    {SKIN_GRID, 846, 232, "GRID"}, {SKIN_ARC, 914, 232, "ARC"}, {SKIN_KEYS, 846, 260, "KEYS"},
    {SKIN_CROW, 914, 260, "CROW"}, {SKIN_MIC, 846, 288, "MIC"}, {SKIN_MAIDEN, 914, 288, "MAIDEN"},
};
#define NTOGGLES ((int)(sizeof toggles / sizeof toggles[0]))

// dividers between the groups
static const double div1_y = 214, div2_y = 326;

// the OUT level: a thin horizontal slider; MUTE under it
static const double lvl_x0 = 884, lvl_x1 = 972, lvl_y = 352;
static const double mute_x = 846, mute_y = 372, mute_w = 128, mute_h = 22;

// the look switch under MUTE: NORNS | TERM
static const double look_x[2] = {846, 912}, look_y = 400, look_w = 62, look_h = 18;

// --- the palette: greys and one muted accent ---------------------------------------------

#define C_BG 0x111214      // the window
#define C_FRAME 0x222327   // the screen's hairline, dividers
#define C_LINE 0x3c3e43    // outlines, the slider's track
#define C_LINE_UP 0x5c5f65 // outlines under the mouse
#define C_DIM 0x55585e     // labels
#define C_SOFT 0x80838a    // toggles that are off
#define C_TEXT 0xc8cbd0    // toggles that are on
#define C_ACCENT 0xa98a5c  // held keys, the level, "on" marks

static void rgb(cairo_t *cr, unsigned c, double a) {
    cairo_set_source_rgba(cr, ((c >> 16) & 0xff) / 255.0, ((c >> 8) & 0xff) / 255.0, (c & 0xff) / 255.0, a);
}

static void font(cairo_t *cr, double size, int bold) {
    cairo_select_font_face(cr, "sans-serif", CAIRO_FONT_SLANT_NORMAL,
                           bold ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL);
    cairo_set_font_size(cr, size);
}

// text centred on x, its middle on y
static void text_c(cairo_t *cr, double x, double y, const char *s) {
    cairo_text_extents_t te;
    cairo_text_extents(cr, s, &te);
    cairo_move_to(cr, x - te.width / 2 - te.x_bearing, y - te.height / 2 - te.y_bearing);
    cairo_show_text(cr, s);
}

static void circle(cairo_t *cr, double x, double y, double r) {
    cairo_new_sub_path(cr);
    cairo_arc(cr, x, y, r, 0, 2 * M_PI);
}

static void rounded_rect(cairo_t *cr, double x, double y, double w, double h, double r) {
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + w - r, y + r, r, -M_PI / 2, 0);
    cairo_arc(cr, x + w - r, y + h - r, r, 0, M_PI / 2);
    cairo_arc(cr, x + r, y + h - r, r, M_PI / 2, M_PI);
    cairo_arc(cr, x + r, y + r, r, M_PI, 3 * M_PI / 2);
    cairo_close_path(cr);
}

// --- geometry ---------------------------------------------------------------------------

void skin_geom(int w, int h, skin_geom_t *g) {
    g->w = w;
    g->h = h;
    g->screen_only = 0;
    double sx = (double)w / (SKIN_W + 2 * SKIN_MARGIN);
    double sy = (double)h / (SKIN_H + 2 * SKIN_MARGIN);
    g->s = sx < sy ? sx : sy;
    g->ox = (w - SKIN_W * g->s) / 2;
    g->oy = (h - SKIN_H * g->s) / 2;
    // the oled in whole device pixels, centred in the screen's area
    int px = (int)floor(fmin(scr_w * g->s / 128, scr_h * g->s / 64));
    g->oled_px = px < 1 ? 1 : px;
    g->oled_x = (int)lround(g->ox + (scr_x + scr_w / 2) * g->s - 64 * g->oled_px);
    g->oled_y = (int)lround(g->oy + (scr_y + scr_h / 2) * g->s - 32 * g->oled_px);
}

void skin_geom_screen(int w, int h, skin_geom_t *g) {
    // the layout's scale and origin still place what is drawn over the screen (the toast)
    skin_geom(w, h, g);
    g->screen_only = 1;
    int px = (int)floor(fmin((double)w / 128, (double)h / 64));
    g->oled_px = px < 1 ? 1 : px;
    g->oled_x = (w - 128 * g->oled_px) / 2;
    g->oled_y = (h - 64 * g->oled_px) / 2;
}

static pt_t to_units(const skin_geom_t *g, double x, double y) {
    pt_t p = {(x - g->ox) / g->s, (y - g->oy) / g->s};
    return p;
}

static double dist(pt_t a, pt_t b) {
    return hypot(a.x - b.x, a.y - b.y);
}

static int in_rect(pt_t p, double x, double y, double w, double h, double pad) {
    return p.x >= x - pad && p.x <= x + w + pad && p.y >= y - pad && p.y <= y + h + pad;
}

int skin_hit(const skin_geom_t *g, double x, double y) {
    if (g->screen_only) {
        return SKIN_NONE;
    }
    pt_t p = to_units(g, x, y);
    for (int i = 0; i < NTOGGLES; i++) {
        if (in_rect(p, toggles[i].x, toggles[i].y, tog_w, tog_h, 2)) {
            return toggles[i].id;
        }
    }
    for (int i = 0; i < 3; i++) {
        if (dist(p, key_pos[i]) <= key_r + 6) {
            return SKIN_K1 + i;
        }
        if (dist(p, enc_pos[i]) <= enc_r + 6) {
            return SKIN_E1 + i;
        }
    }
    if (p.x >= lvl_x0 - 8 && p.x <= lvl_x1 + 8 && fabs(p.y - lvl_y) <= 10) {
        return SKIN_FADER;
    }
    if (in_rect(p, mute_x, mute_y, mute_w, mute_h, 2)) {
        return SKIN_MUTE;
    }
    for (int i = 0; i < 2; i++) {
        if (in_rect(p, look_x[i], look_y, look_w, look_h, 2)) {
            return i ? SKIN_LOOK_TERM : SKIN_LOOK_NORNS;
        }
    }
    return SKIN_NONE;
}

double skin_fader_value(const skin_geom_t *g, double x, double y) {
    (void)y;
    double v = ((x - g->ox) / g->s - lvl_x0) / (lvl_x1 - lvl_x0);
    return v < 0 ? 0 : v > 1 ? 1 : v;
}

int skin_oled_pixel(const skin_geom_t *g, double x, double y, int *ox, int *oy) {
    int px = (int)floor((x - g->oled_x) / g->oled_px), py = (int)floor((y - g->oled_y) / g->oled_px);
    if (px < 0 || px > 127 || py < 0 || py > 63) {
        return 0;
    }
    *ox = px;
    *oy = py;
    return 1;
}

int skin_nearest_enc(const skin_geom_t *g, double x, double y) {
    double left = 0, width = g->w;
    if (!g->screen_only) {
        pt_t p = to_units(g, x, y);
        if (p.x >= col_x - 12) {
            int best = 0;
            for (int i = 1; i < 3; i++) {
                if (dist(p, enc_pos[i]) < dist(p, enc_pos[best])) {
                    best = i;
                }
            }
            return best + 1;
        }
        left = g->ox + scr_x * g->s;
        width = scr_w * g->s;
    }
    int n = width > 0 ? (int)((x - left) * 3 / width) + 1 : 2;
    return n < 1 ? 1 : n > 3 ? 3 : n;
}

// --- drawing ----------------------------------------------------------------------------

static void norns_static(cairo_t *cr, const skin_geom_t *g) {
    cairo_save(cr);
    rgb(cr, g->screen_only ? 0x000000 : C_BG, 1);
    cairo_paint(cr);
    if (g->screen_only) {
        cairo_restore(cr);
        return;
    }
    cairo_translate(cr, g->ox, g->oy);
    cairo_scale(cr, g->s, g->s);

    // the screen: black, a hairline round it
    rounded_rect(cr, scr_x, scr_y, scr_w, scr_h, 4);
    rgb(cr, 0x000000, 1);
    cairo_fill_preserve(cr);
    cairo_set_line_width(cr, 1);
    rgb(cr, C_FRAME, 1);
    cairo_stroke(cr);

    // the names of the keys and knobs, small, under them
    static const char *kn[3] = {"K1", "K2", "K3"}, *en[3] = {"E1", "E2", "E3"};
    font(cr, 9, 0);
    rgb(cr, C_DIM, 1);
    for (int i = 0; i < 3; i++) {
        text_c(cr, key_pos[i].x, key_pos[i].y + key_r + 11, kn[i]);
        text_c(cr, enc_pos[i].x, enc_pos[i].y + enc_r + 11, en[i]);
    }

    // dividers between the groups
    cairo_set_line_width(cr, 1);
    rgb(cr, C_FRAME, 1);
    cairo_move_to(cr, col_x + 4, div1_y + 0.5);
    cairo_line_to(cr, col_x + col_w - 4, div1_y + 0.5);
    cairo_move_to(cr, col_x + 4, div2_y + 0.5);
    cairo_line_to(cr, col_x + col_w - 4, div2_y + 0.5);
    cairo_stroke(cr);

    // the level's name
    font(cr, 9, 0);
    rgb(cr, C_DIM, 1);
    text_c(cr, col_x + 16, lvl_y, "OUT");
    cairo_restore(cr);
}

// a key: an outline; filled with the accent while held
static void draw_key(cairo_t *cr, pt_t c, int down, int hover) {
    circle(cr, c.x, c.y, key_r);
    if (down) {
        rgb(cr, C_ACCENT, 1);
        cairo_fill(cr);
        return;
    }
    cairo_set_line_width(cr, 1.2);
    rgb(cr, hover ? C_LINE_UP : C_LINE, 1);
    cairo_stroke(cr);
}

// an endless knob: an outline and a short tick that turns with it
#define TICK_STEP (2 * M_PI / 32)
static void draw_knob(cairo_t *cr, pt_t c, int ticks, int hover) {
    circle(cr, c.x, c.y, enc_r);
    cairo_set_line_width(cr, 1.2);
    rgb(cr, hover ? C_LINE_UP : C_LINE, 1);
    cairo_stroke(cr);
    double a = -M_PI / 2 + ticks * TICK_STEP;
    cairo_set_line_width(cr, 1.6);
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_move_to(cr, c.x + cos(a) * enc_r * 0.35, c.y + sin(a) * enc_r * 0.35);
    cairo_line_to(cr, c.x + cos(a) * enc_r * 0.78, c.y + sin(a) * enc_r * 0.78);
    rgb(cr, hover ? C_TEXT : C_SOFT, 1);
    cairo_stroke(cr);
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
}

// a toggle: its word; on, brighter with a short accent line under it
static void draw_toggle(cairo_t *cr, double x, double y, double w, double h, const char *label, int on, int hover,
                        int down) {
    if (hover || down) {
        rounded_rect(cr, x, y, w, h, 4);
        rgb(cr, 0xffffff, down ? 0.07 : 0.035);
        cairo_fill(cr);
    }
    font(cr, 10, 1);
    rgb(cr, on || hover ? C_TEXT : C_SOFT, 1);
    text_c(cr, x + w / 2, y + h / 2 - 1, label);
    if (on) {
        cairo_text_extents_t te;
        cairo_text_extents(cr, label, &te);
        cairo_set_line_width(cr, 1.5);
        rgb(cr, C_ACCENT, 1);
        cairo_move_to(cr, x + w / 2 - te.width / 2, y + h - 3);
        cairo_line_to(cr, x + w / 2 + te.width / 2, y + h - 3);
        cairo_stroke(cr);
    }
}

static int toggle_on(int id, const skin_state_t *st) {
    switch (id) {
    case SKIN_GRID:
        return st->grid_open;
    case SKIN_ARC:
        return st->arc_open;
    case SKIN_KEYS:
        return st->keys_open;
    case SKIN_CROW:
        return st->crow_open;
    case SKIN_MIC:
        return st->input != SKIN_INPUT_OFF;
    default:
        return 0;
    }
}

// the OUT level: a thin track, lit up to a small cap (not lit while muted)
static void draw_level(cairo_t *cr, const skin_state_t *st) {
    double v = st->out_level < 0 ? 0 : st->out_level > 1 ? 1 : st->out_level;
    double cx = lvl_x0 + v * (lvl_x1 - lvl_x0);
    int hover = st->hover == SKIN_FADER;
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_set_line_width(cr, 2);
    rgb(cr, C_LINE, 1);
    cairo_move_to(cr, lvl_x0, lvl_y);
    cairo_line_to(cr, lvl_x1, lvl_y);
    cairo_stroke(cr);
    if (!st->out_muted && v > 0) {
        rgb(cr, C_ACCENT, 0.9);
        cairo_move_to(cr, lvl_x0, lvl_y);
        cairo_line_to(cr, cx, lvl_y);
        cairo_stroke(cr);
    }
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
    circle(cr, cx, lvl_y, hover ? 5.5 : 4.5);
    rgb(cr, hover ? C_TEXT : C_SOFT, 1);
    cairo_fill(cr);
}

// a message at the bottom right of the screen, a dark pill
static void draw_toast(cairo_t *cr, const skin_geom_t *g, const char *text) {
    font(cr, 13, 1);
    cairo_text_extents_t te;
    cairo_text_extents(cr, text, &te);
    double h = 30, w = te.x_advance + 28;
    double right = scr_x + scr_w - 12, bottom = scr_y + scr_h - 12;
    if (g->screen_only) {
        // the canvas is the screen: its corner, in units
        right = (g->w - g->ox) / g->s - 12;
        bottom = (g->h - g->oy) / g->s - 12;
    }
    if (w > scr_w - 24) {
        w = scr_w - 24;
    }
    double x = right - w, y = bottom - h;
    rounded_rect(cr, x, y, w, h, h / 2);
    rgb(cr, 0x1c1d20, 0.94);
    cairo_fill(cr);
    cairo_save(cr);
    cairo_rectangle(cr, x + 10, y, w - 20, h);
    cairo_clip(cr);
    cairo_move_to(cr, x + 14 - te.x_bearing, y + h / 2 - te.height / 2 - te.y_bearing);
    rgb(cr, C_TEXT, 1);
    cairo_show_text(cr, text);
    cairo_restore(cr);
}

static void draw_switch(cairo_t *cr, const skin_state_t *st);

static void norns_controls(cairo_t *cr, const skin_geom_t *g, const skin_state_t *st) {
    cairo_save(cr);
    cairo_translate(cr, g->ox, g->oy);
    cairo_scale(cr, g->s, g->s);
    if (!g->screen_only) {
        for (int i = 0; i < 3; i++) {
            draw_key(cr, key_pos[i], st->key_down[i], st->hover == SKIN_K1 + i);
            draw_knob(cr, enc_pos[i], st->enc_ticks[i], st->hover == SKIN_E1 + i);
        }
        static const char *input_label[] = {"OFF", "MIC", "SYS", "APP"};
        for (int i = 0; i < NTOGGLES; i++) {
            const toggle_t *t = &toggles[i];
            const char *label = t->label;
            if (t->id == SKIN_MIC && st->input >= SKIN_INPUT_OFF && st->input <= SKIN_INPUT_APP) {
                label = input_label[st->input];
            }
            draw_toggle(cr, t->x, t->y, tog_w, tog_h, label, toggle_on(t->id, st), st->hover == t->id,
                        st->button_down == t->id);
        }
        draw_level(cr, st);
        draw_toggle(cr, mute_x, mute_y, mute_w, mute_h, "MUTE", st->out_muted, st->hover == SKIN_MUTE,
                    st->button_down == SKIN_MUTE);
        draw_switch(cr, st);
    }
    if (st->toast != NULL && st->toast[0] != '\0') {
        draw_toast(cr, g, st->toast);
    }
    cairo_restore(cr);
}

static void norns_oled(cairo_t *cr, const skin_geom_t *g, cairo_surface_t *oled) {
    cairo_save(cr);
    if (g->screen_only) {
        cairo_rectangle(cr, g->oled_x, g->oled_y, 128 * g->oled_px, 64 * g->oled_px);
    } else {
        // the screen's area, inside its hairline, so the oled can be redrawn on its own
        cairo_save(cr);
        cairo_translate(cr, g->ox, g->oy);
        cairo_scale(cr, g->s, g->s);
        rounded_rect(cr, scr_x + 1, scr_y + 1, scr_w - 2, scr_h - 2, 3);
        cairo_restore(cr);
    }
    cairo_clip(cr);
    rgb(cr, 0x000000, 1);
    cairo_paint(cr);

    cairo_save(cr);
    cairo_translate(cr, g->oled_x, g->oled_y);
    cairo_scale(cr, g->oled_px, g->oled_px);
    cairo_set_source_surface(cr, oled, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
    cairo_rectangle(cr, 0, 0, 128, 64);
    cairo_fill(cr);
    cairo_restore(cr);
    cairo_restore(cr);
}

// --- the look ---------------------------------------------------------------------------

typedef struct {
    const char *name;
    double fg[3];   // the phosphor, the text
    double bg[3];   // the window
    double pane[3]; // the screen's glass
    double on[3];   // what is on
    double dim;     // labels, a fraction of fg
    int grid;       // unlit pixels faintly, a hairline between pixels (modern)
} term_palette_t;

static const term_palette_t term_palettes[SKIN_PALETTES] = {
    {"green", {0.33, 1.00, 0.55}, {0.035, 0.045, 0.04}, {0.012, 0.024, 0.016}, {0.33, 1.00, 0.55}, 0.38, 0},
    {"amber", {1.00, 0.69, 0.18}, {0.045, 0.038, 0.03}, {0.024, 0.016, 0.008}, {1.00, 0.69, 0.18}, 0.38, 0},
    {"modern", {0.84, 0.86, 0.83}, {0.06, 0.065, 0.075}, {0.035, 0.04, 0.05}, {0.45, 0.85, 0.55}, 0.42, 1},
};

static skin_look_t look = {0, SKIN_PALETTE_GREEN, 1};

skin_look_t skin_look_default(void) {
    skin_look_t l = {0, SKIN_PALETTE_GREEN, 1};
    return l;
}

void skin_set_look(const skin_look_t *l) {
    look.term = l->term != 0;
    look.palette = l->palette >= 0 && l->palette < SKIN_PALETTES ? l->palette : SKIN_PALETTE_GREEN;
    look.glow = l->glow != 0;
}

skin_look_t skin_get_look(void) {
    return look;
}

const char *skin_palette_name(int palette) {
    return palette >= 0 && palette < SKIN_PALETTES ? term_palettes[palette].name : term_palettes[0].name;
}

int skin_palette_by_name(const char *name) {
    for (int i = 0; name != NULL && i < SKIN_PALETTES; i++) {
        if (strcmp(name, term_palettes[i].name) == 0) {
            return i;
        }
    }
    return -1;
}

void skin_look_format(const skin_look_t *l, char *buf, size_t n) {
    snprintf(buf, n, "look %s palette %s glow %d\n", l->term ? "term" : "norns", skin_palette_name(l->palette),
             l->glow != 0);
}

skin_look_t skin_look_parse(const char *text) {
    skin_look_t l = skin_look_default();
    char key[16], val[16];
    int used = 0;
    while (text != NULL && sscanf(text, " %15s %15s%n", key, val, &used) == 2) {
        text += used;
        if (strcmp(key, "look") == 0) {
            if (strcmp(val, "term") == 0 || strcmp(val, "norns") == 0) {
                l.term = strcmp(val, "term") == 0;
            }
        } else if (strcmp(key, "palette") == 0) {
            int p = skin_palette_by_name(val);
            l.palette = p >= 0 ? p : l.palette;
        } else if (strcmp(key, "glow") == 0 && (strcmp(val, "0") == 0 || strcmp(val, "1") == 0)) {
            l.glow = val[0] == '1';
        }
    }
    return l;
}

// --- TERM: the column in a monospace font ----------------------------------------------

static const term_palette_t *pal(void) {
    return &term_palettes[look.palette];
}

static void trgb(cairo_t *cr, const double c[3], double a) {
    cairo_set_source_rgba(cr, c[0], c[1], c[2], a);
}

static void mono(cairo_t *cr, double size, int bold) {
    cairo_select_font_face(cr, "DejaVu Sans Mono", CAIRO_FONT_SLANT_NORMAL,
                           bold ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL);
    cairo_set_font_size(cr, size);
}

// monospace text centred on x by its advance, its middle on y; and from x
static void mono_c(cairo_t *cr, double x, double y, const char *s) {
    cairo_text_extents_t te;
    cairo_text_extents(cr, s, &te);
    cairo_move_to(cr, x - te.x_advance / 2, y - te.height / 2 - te.y_bearing);
    cairo_show_text(cr, s);
}

static void mono_l(cairo_t *cr, double x, double y, const char *s) {
    cairo_text_extents_t te;
    cairo_text_extents(cr, s, &te);
    cairo_move_to(cr, x, y - te.height / 2 - te.y_bearing);
    cairo_show_text(cr, s);
}

// the screen's area in device pixels: the window's screen, or all of it (screen only)
static void screen_area(const skin_geom_t *g, double *x, double *y, double *w, double *h) {
    if (g->screen_only) {
        *x = 0, *y = 0, *w = g->w, *h = g->h;
    } else {
        *x = round(g->ox + scr_x * g->s), *y = round(g->oy + scr_y * g->s);
        *w = round(scr_w * g->s), *h = round(scr_h * g->s);
    }
}

static void term_dashed(cairo_t *cr, double y) {
    for (double x = col_x; x < col_x + col_w; x += 6) {
        cairo_rectangle(cr, x, y, 3, 1);
    }
    trgb(cr, pal()->fg, 0.22);
    cairo_fill(cr);
}

static void term_static(cairo_t *cr, const skin_geom_t *g) {
    const term_palette_t *p = pal();
    cairo_save(cr);
    trgb(cr, g->screen_only ? p->pane : p->bg, 1);
    cairo_paint(cr);
    if (g->screen_only) {
        cairo_restore(cr);
        return;
    }
    double x, y, w, h;
    screen_area(g, &x, &y, &w, &h);
    cairo_rectangle(cr, x + 0.5, y + 0.5, w - 1, h - 1);
    trgb(cr, p->pane, 1);
    cairo_fill_preserve(cr);
    cairo_set_line_width(cr, 1);
    trgb(cr, p->fg, 0.14);
    cairo_stroke(cr);

    cairo_translate(cr, g->ox, g->oy);
    cairo_scale(cr, g->s, g->s);
    mono(cr, 10, 0);
    trgb(cr, p->fg, p->dim);
    static const char *en[3] = {"E1", "E2", "E3"};
    for (int i = 0; i < 3; i++) {
        mono_c(cr, enc_pos[i].x, enc_pos[i].y + 20, en[i]);
    }
    mono_l(cr, col_x, lvl_y, "OUT");
    term_dashed(cr, div1_y);
    term_dashed(cr, div2_y);
    cairo_restore(cr);
}

// a key: a text box, inverted while held
static void term_key(cairo_t *cr, int i, int down, int hover) {
    const term_palette_t *p = pal();
    char s[4] = {'K', (char)('1' + i), 0, 0};
    cairo_rectangle(cr, key_pos[i].x - 17.5, key_pos[i].y - 11.5, 35, 23);
    if (down) {
        trgb(cr, p->on, 1);
        cairo_fill(cr);
        trgb(cr, p->pane, 1);
    } else {
        trgb(cr, p->fg, hover ? 0.9 : 0.55);
        cairo_set_line_width(cr, 1);
        cairo_stroke(cr);
        trgb(cr, p->fg, hover ? 1 : 0.9);
    }
    mono(cr, 12, 1);
    mono_c(cr, key_pos[i].x, key_pos[i].y, s);
}

// an endless knob: a ring of 12 dots and a pointer that turns with it
#define TERM_TICK_STEP (2 * M_PI / 24)
static void term_knob(cairo_t *cr, int i, int ticks, int hover) {
    const term_palette_t *p = pal();
    double cx = enc_pos[i].x, cy = enc_pos[i].y - 4;
    for (int d = 0; d < 12; d++) {
        double t = -M_PI / 2 + d * 2 * M_PI / 12;
        cairo_rectangle(cr, cx + cos(t) * 14 - 1.5, cy + sin(t) * 14 - 1.5, 3, 3);
    }
    trgb(cr, p->fg, hover ? 0.5 : 0.28);
    cairo_fill(cr);
    double a = -M_PI / 2 + ticks * TERM_TICK_STEP;
    cairo_move_to(cr, cx, cy);
    cairo_line_to(cr, cx + cos(a) * 9, cy + sin(a) * 9);
    trgb(cr, p->fg, 1);
    cairo_set_line_width(cr, 2);
    cairo_stroke(cr);
    cairo_rectangle(cr, cx + cos(a) * 14 - 2.5, cy + sin(a) * 14 - 2.5, 5, 5);
    cairo_fill(cr);
}

// a line of text that is a toggle: bright and bold when on, brighter under the mouse
static void term_text(cairo_t *cr, double x, double y, const char *s, int on, int hover) {
    const term_palette_t *p = pal();
    mono(cr, 11, on);
    trgb(cr, on ? p->on : p->fg, on || hover ? 1 : p->dim + 0.2);
    mono_l(cr, x, y + 11, s);
}

static void term_controls(cairo_t *cr, const skin_geom_t *g, const skin_state_t *st);

// --- TERM: the screen as phosphor ------------------------------------------------------

// the glow: the frame blurred (a gaussian, sigma 1.6 oled pixels) at twice the resolution,
// in two passes (rows, then columns), so it stays cheap on a small computer
#define GLOW_SIGMA 1.6
#define GLOW_TAPS 9
static float glow_w[2][GLOW_TAPS]; // per half pixel: even and odd samples
static float glow_norm;            // 1 / (the sum of the weights)^2
static float glow_rows[64][256];
static cairo_surface_t *phosphor = NULL; // 128x64: the frame in the palette's colour
static cairo_surface_t *glow = NULL;     // 256x128: its glow
static float level_alpha[256];           // the oled's grey -> the phosphor's alpha

static void glow_init(void) {
    static int done = 0;
    if (done) {
        return;
    }
    done = 1;
    double sum = 0;
    for (int par = 0; par < 2; par++) {
        // sample centre (x2 + 0.5) / 2: a quarter (even x2) or three quarters (odd) into its pixel
        double off = par ? 0.75 : 0.25;
        for (int k = 0; k < GLOW_TAPS; k++) {
            double d = (k - GLOW_TAPS / 2) + 0.5 - off;
            glow_w[par][k] = (float)exp(-(d * d) / (2 * GLOW_SIGMA * GLOW_SIGMA));
            if (par == 0) {
                sum += glow_w[par][k];
            }
        }
    }
    glow_norm = (float)(1.0 / (sum * sum));
    for (int v = 0; v < 256; v++) {
        level_alpha[v] = (float)pow(v / 255.0, 0.8);
    }
}

static unsigned argb(const double c[3], double a) {
    unsigned A = (unsigned)lround(a * 255);
    return A << 24 | (unsigned)lround(c[0] * A) << 16 | (unsigned)lround(c[1] * A) << 8 | (unsigned)lround(c[2] * A);
}

// the frame (cairo RGB24, grey) to the phosphor and its glow. the glow again only where the
// frame changed (and as far as it reaches), all of it when the look changed; nothing when the
// frame is the same (the window draws it again for the column, a message)
#define GLOW_ALPHA 0.28 // how strong the glow is over the glass

// opaque: the glass with the glow over it (copied to the window, not blended: cheaper)
static uint32_t over_glass(const term_palette_t *p, double a) {
    unsigned c[3];
    for (int i = 0; i < 3; i++) {
        c[i] = (unsigned)lround((p->pane[i] * (1 - a) + p->fg[i] * a) * 255);
    }
    return 0xff000000u | c[0] << 16 | c[1] << 8 | c[2];
}
static void phosphor_from(cairo_surface_t *oled, int with_glow) {
    const term_palette_t *p = pal();
    static uint32_t last[64][128];
    static int last_palette = -1, last_glow = -1;
    static float lit[64][128];
    if (phosphor == NULL) {
        phosphor = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 128, 64);
        glow = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 256, 128);
    }
    cairo_surface_flush(oled);
    const unsigned char *src = cairo_image_surface_get_data(oled);
    int ss = cairo_image_surface_get_stride(oled);
    // what changed, in oled pixels (x0 > x1: nothing)
    int all = look.palette != last_palette || with_glow != last_glow;
    int x0 = all ? 0 : 128, x1 = all ? 127 : -1, y0 = all ? 0 : 64, y1 = all ? 63 : -1;
    for (int y = 0; y < 64; y++) {
        const uint32_t *row = (const uint32_t *)(src + y * ss);
        if (!all && memcmp(last[y], row, sizeof last[y]) == 0) {
            continue;
        }
        for (int x = 0; x < 128; x++) {
            if (all || last[y][x] != row[x]) {
                x0 = x < x0 ? x : x0;
                x1 = x > x1 ? x : x1;
            }
        }
        y0 = y < y0 ? y : y0;
        y1 = y;
        memcpy(last[y], row, sizeof last[y]);
    }
    if (x0 > x1) {
        return;
    }
    last_palette = look.palette;
    last_glow = with_glow;
    cairo_surface_flush(phosphor);
    unsigned char *dst = cairo_image_surface_get_data(phosphor);
    int ds = cairo_image_surface_get_stride(phosphor);
    float unlit = p->grid ? 0.035f : 0;
    for (int y = y0; y <= y1; y++) {
        uint32_t *out = (uint32_t *)(dst + y * ds);
        for (int x = x0; x <= x1; x++) {
            unsigned v = (last[y][x] >> 16) & 0xff;
            float a = level_alpha[v];
            lit[y][x] = v / 255.0f;
            out[x] = argb(p->fg, a > unlit ? a : unlit);
        }
    }
    cairo_surface_mark_dirty(phosphor);
    if (!with_glow) {
        return;
    }
    // the glow's samples (twice the resolution) that a change in x0-x1, y0-y1 reaches
    int r = GLOW_TAPS / 2;
    int gx0 = 2 * (x0 - r), gx1 = 2 * (x1 + r) + 1, gy0 = 2 * (y0 - r), gy1 = 2 * (y1 + r) + 1;
    gx0 = gx0 < 0 ? 0 : gx0, gy0 = gy0 < 0 ? 0 : gy0;
    gx1 = gx1 > 255 ? 255 : gx1, gy1 = gy1 > 127 ? 127 : gy1;
    // rows: the changed ones
    for (int y = y0; y <= y1; y++) {
        for (int x2 = gx0; x2 <= gx1; x2++) {
            int par = x2 & 1, base = x2 >> 1;
            float sum = 0;
            for (int k = 0; k < GLOW_TAPS; k++) {
                int xx = base + k - r;
                if (xx >= 0 && xx < 128) {
                    sum += glow_w[par][k] * lit[y][xx];
                }
            }
            glow_rows[y][x2] = sum;
        }
    }
    // columns
    cairo_surface_flush(glow);
    unsigned char *gd = cairo_image_surface_get_data(glow);
    int gs = cairo_image_surface_get_stride(glow);
    for (int y2 = gy0; y2 <= gy1; y2++) {
        int par = y2 & 1, base = y2 >> 1;
        uint32_t *out = (uint32_t *)(gd + y2 * gs);
        for (int x2 = gx0; x2 <= gx1; x2++) {
            float sum = 0;
            for (int k = 0; k < GLOW_TAPS; k++) {
                int yy = base + k - r;
                if (yy >= 0 && yy < 64) {
                    sum += glow_w[par][k] * glow_rows[yy][x2];
                }
            }
            float a = sum * glow_norm * 1.8f;
            out[x2] = over_glass(p, (a <= 0 ? 0 : a > 1 ? 1 : a) * GLOW_ALPHA);
        }
    }
    cairo_surface_mark_dirty(glow);
}

void skin_oled_damage(const skin_geom_t *g, int x0, int y0, int x1, int y1, int *x, int *y, int *w, int *h) {
    // the glow reaches GLOW_TAPS / 2 oled pixels, and its smoothing one more
    int m = look.term && look.glow ? GLOW_TAPS / 2 + 1 : 0;
    int px = g->oled_px;
    int l = g->oled_x + (x0 - m) * px - 2, t = g->oled_y + (y0 - m) * px - 2;
    int r = g->oled_x + (x1 + 1 + m) * px + 2, b = g->oled_y + (y1 + 1 + m) * px + 2;
    l = l < 0 ? 0 : l, t = t < 0 ? 0 : t;
    r = r > g->w ? g->w : r, b = b > g->h ? g->h : b;
    *x = l, *y = t, *w = r > l ? r - l : 0, *h = b > t ? b - t : 0;
}

static void term_oled(cairo_t *cr, const skin_geom_t *g, cairo_surface_t *oled) {
    const term_palette_t *p = pal();
    glow_init();
    double x, y, w, h;
    screen_area(g, &x, &y, &w, &h);
    cairo_save(cr);
    // the glass, inside its hairline: all of it is drawn again, so nothing builds up
    if (g->screen_only) {
        cairo_rectangle(cr, x, y, w, h);
    } else {
        cairo_rectangle(cr, x + 1, y + 1, w - 2, h - 2);
    }
    cairo_clip(cr);
    trgb(cr, p->pane, 1);
    cairo_paint(cr);

    phosphor_from(oled, look.glow);
    double px = g->oled_px;
    if (look.glow) {
        cairo_save(cr);
        cairo_translate(cr, g->oled_x, g->oled_y);
        cairo_scale(cr, px / 2, px / 2);
        cairo_set_source_surface(cr, glow, 0, 0);
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_BILINEAR);
        cairo_pattern_set_extend(cairo_get_source(cr), CAIRO_EXTEND_PAD);
        cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
        cairo_rectangle(cr, 0, 0, 256, 128);
        cairo_fill(cr);
        cairo_restore(cr);
    }
    cairo_save(cr);
    cairo_translate(cr, g->oled_x, g->oled_y);
    cairo_scale(cr, px, px);
    cairo_set_source_surface(cr, phosphor, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
    cairo_rectangle(cr, 0, 0, 128, 64);
    cairo_fill(cr);
    cairo_restore(cr);
    if (p->grid && px >= 4) {
        // a hairline between pixels, in the glass's colour
        for (int i = 1; i <= 128; i++) {
            cairo_rectangle(cr, g->oled_x + i * px - 1, g->oled_y, 1, 64 * px);
        }
        for (int i = 1; i <= 64; i++) {
            cairo_rectangle(cr, g->oled_x, g->oled_y + i * px - 1, 128 * px, 1);
        }
        trgb(cr, p->pane, 1);
        cairo_fill(cr);
    }
    cairo_restore(cr);
}

// the OUT level as a bar of cells, lit up to the level (none while muted)
static void term_level(cairo_t *cr, const skin_state_t *st) {
    const term_palette_t *p = pal();
    double v = st->out_level < 0 ? 0 : st->out_level > 1 ? 1 : st->out_level;
    int cells = 11, lit = (int)lround(v * cells), hover = st->hover == SKIN_FADER;
    for (int i = 0; i < cells; i++) {
        cairo_rectangle(cr, 874 + i * 9, lvl_y - 6, 7, 12);
        trgb(cr, p->fg, st->out_muted ? 0.12 : i < lit ? 0.95 : hover ? 0.24 : 0.14);
        cairo_fill(cr);
    }
}

// a message at the bottom right of the screen: an inverted text box
static void term_toast(cairo_t *cr, const skin_geom_t *g, const char *text) {
    const term_palette_t *p = pal();
    mono(cr, 13, 1);
    cairo_text_extents_t te;
    cairo_text_extents(cr, text, &te);
    double h = 24, w = te.x_advance + 24;
    double right = scr_x + scr_w - 14, bottom = scr_y + scr_h - 14;
    if (g->screen_only) {
        right = (g->w - g->ox) / g->s - 14;
        bottom = (g->h - g->oy) / g->s - 14;
    }
    if (w > scr_w - 28) {
        w = scr_w - 28;
    }
    double x = right - w, y = bottom - h;
    cairo_rectangle(cr, x, y, w, h);
    trgb(cr, p->fg, 0.92);
    cairo_fill(cr);
    cairo_save(cr);
    cairo_rectangle(cr, x + 8, y, w - 16, h);
    cairo_clip(cr);
    trgb(cr, p->pane, 1);
    mono_l(cr, x + 12, y + h / 2, text);
    cairo_restore(cr);
}

static void term_controls(cairo_t *cr, const skin_geom_t *g, const skin_state_t *st) {
    cairo_save(cr);
    cairo_translate(cr, g->ox, g->oy);
    cairo_scale(cr, g->s, g->s);
    if (!g->screen_only) {
        for (int i = 0; i < 3; i++) {
            term_key(cr, i, st->key_down[i], st->hover == SKIN_K1 + i);
            term_knob(cr, i, st->enc_ticks[i], st->hover == SKIN_E1 + i);
        }
        static const char *input_label[] = {"OFF", "MIC", "SYS", "APP"};
        char s[24];
        for (int i = 0; i < NTOGGLES; i++) {
            const toggle_t *t = &toggles[i];
            int hover = st->hover == t->id || st->button_down == t->id;
            if (t->id == SKIN_MIC) {
                int in = st->input >= SKIN_INPUT_OFF && st->input <= SKIN_INPUT_APP ? st->input : 0;
                snprintf(s, sizeof s, "IN:%s", input_label[in]);
            } else if (t->id == SKIN_MAIDEN) {
                snprintf(s, sizeof s, "> MAIDEN");
            } else {
                snprintf(s, sizeof s, "[%s] %s", toggle_on(t->id, st) ? "x" : " ", t->label);
            }
            term_text(cr, t->x, t->y, s, toggle_on(t->id, st), hover);
        }
        term_level(cr, st);
        term_text(cr, 884, mute_y, st->out_muted ? "[x] MUTE" : "[ ] MUTE", st->out_muted,
                  st->hover == SKIN_MUTE || st->button_down == SKIN_MUTE);
        draw_switch(cr, st);
    }
    if (st->toast != NULL && st->toast[0] != '\0') {
        term_toast(cr, g, st->toast);
    }
    cairo_restore(cr);
}

// the look switch: two words, the one in use filled (both looks have it, under MUTE)
static void draw_switch(cairo_t *cr, const skin_state_t *st) {
    static const double norns_fg[3] = {0.78, 0.80, 0.82}, norns_ink[3] = {0.07, 0.07, 0.08};
    const double *fg = look.term ? pal()->fg : norns_fg, *ink = look.term ? pal()->pane : norns_ink;
    double dim = look.term ? pal()->dim + 0.2 : 0.55;
    static const char *word[2] = {"NORNS", "TERM"};
    for (int i = 0; i < 2; i++) {
        int on = i == look.term, id = i ? SKIN_LOOK_TERM : SKIN_LOOK_NORNS;
        int hover = st->hover == id || st->button_down == id;
        cairo_rectangle(cr, look_x[i] + 0.5, look_y + 0.5, look_w - 1, look_h - 1);
        if (on) {
            trgb(cr, fg, hover ? 1 : 0.9);
            cairo_fill(cr);
            trgb(cr, ink, 1);
        } else {
            trgb(cr, fg, hover ? 0.6 : 0.3);
            cairo_set_line_width(cr, 1);
            cairo_stroke(cr);
            trgb(cr, fg, hover ? 1 : dim);
        }
        if (look.term) {
            mono(cr, 10, 1);
            mono_c(cr, look_x[i] + look_w / 2, look_y + look_h / 2, word[i]);
        } else {
            font(cr, 10, 1);
            text_c(cr, look_x[i] + look_w / 2, look_y + look_h / 2, word[i]);
        }
    }
}

// --- the drawing, in the look in use ----------------------------------------------------

void skin_draw_static(cairo_t *cr, const skin_geom_t *g) {
    if (look.term) {
        term_static(cr, g);
    } else {
        norns_static(cr, g);
    }
}

void skin_draw_controls(cairo_t *cr, const skin_geom_t *g, const skin_state_t *st) {
    if (look.term) {
        term_controls(cr, g, st);
    } else {
        norns_controls(cr, g, st);
    }
}

void skin_draw_oled(cairo_t *cr, const skin_geom_t *g, cairo_surface_t *oled) {
    if (look.term) {
        term_oled(cr, g, oled);
    } else {
        norns_oled(cr, g, oled);
    }
}
