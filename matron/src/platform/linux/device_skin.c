/*
 * device_skin.c: see device_skin.h
 */

#include <math.h>
#include <stddef.h>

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

void skin_draw_static(cairo_t *cr, const skin_geom_t *g) {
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

void skin_draw_controls(cairo_t *cr, const skin_geom_t *g, const skin_state_t *st) {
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
    }
    if (st->toast != NULL && st->toast[0] != '\0') {
        draw_toast(cr, g, st->toast);
    }
    cairo_restore(cr);
}

void skin_draw_oled(cairo_t *cr, const skin_geom_t *g, cairo_surface_t *oled) {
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
