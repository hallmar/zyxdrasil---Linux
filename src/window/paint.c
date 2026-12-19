// drawing Zyxdrasil's window: see paint.h.

#include "paint.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

static void colour(cairo_t *cr, const double c[3], double alpha) {
    cairo_set_source_rgba(cr, c[0], c[1], c[2], alpha);
}

// --- text --------------------------------------------------------------------------------

typedef enum { LEFT, CENTRE } align_t;

// the column's typeface: monospace, as a terminal's
static void face(cairo_t *cr, double size, bool bold) {
    cairo_select_font_face(cr, "DejaVu Sans Mono", CAIRO_FONT_SLANT_NORMAL,
                           bold ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL);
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

// --- units and clipping ------------------------------------------------------------------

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

// --- the COLOR button: filled with the colour, its name on it ------------------------------

static void paint_color(cairo_t *cr, const palette_t *pal, const panel_t *p) {
    rect_t r = LAYOUT_COLOR;
    bool up = p->hover == CONTROL_COLOR || p->pressed == CONTROL_COLOR;
    cairo_rectangle(cr, r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1);
    colour(cr, pal->ink, up ? 1 : 0.85);
    cairo_fill(cr);
    face(cr, 10, true);
    colour(cr, pal->glass, 1);
    words(cr, r.x + r.w / 2, r.y + r.h / 2, "COLOR", CENTRE);
}

// --- the audio meter: DSP on the left, DROP on the right, at the column's top -------------------

// a figure of the meter: faint, in the "on" colour (bold) when it is high, brighter under the mouse
static void meter_part(cairo_t *cr, const palette_t *pal, double x, double y, const char *s, bool high, bool up,
                       bool right) {
    face(cr, 10, high);
    colour(cr, high ? pal->on : pal->ink, high || up ? 1 : pal->faint + 0.1);
    double width = advance(cr, s);
    words(cr, right ? x - width : x, y, s, LEFT);
}

static void paint_meter(cairo_t *cr, const palette_t *pal, const panel_t *p) {
    rect_t r = LAYOUT_METER;
    bool up = p->hover == CONTROL_METER || p->pressed == CONTROL_METER;
    double y = r.y + r.h / 2;
    char s[24];
    if (p->dsp < 0) {
        snprintf(s, sizeof s, "DSP --");
    } else {
        snprintf(s, sizeof s, "DSP %d%%", p->dsp > 999 ? 999 : p->dsp);
    }
    meter_part(cr, pal, r.x, y, s, p->dsp_high, up, false);
    if (p->drops > 999) {
        snprintf(s, sizeof s, "DROP 999+");
    } else {
        snprintf(s, sizeof s, "DROP %u", p->drops);
    }
    meter_part(cr, pal, r.x + r.w, y, s, p->drop_fresh, up, true);
}

// --- the controls ------------------------------------------------------------------------------

static void labels(cairo_t *cr, const palette_t *pal) {
    face(cr, 10, false);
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
static void toggle(cairo_t *cr, const palette_t *pal, double x, double y, const char *s, bool on, bool up) {
    face(cr, 11, on);
    colour(cr, on ? pal->on : pal->ink, on || up ? 1 : pal->faint + 0.2);
    words(cr, x, y, s, LEFT);
}

static void controls(cairo_t *cr, const layout_t *l, const palette_t *pal, const panel_t *p) {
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
        face(cr, 12, true);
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
        toggle(cr, pal, r.x, r.y + r.h / 2, s, on, up);
    }

    // OUT: a bar of 11 cells, lit up to the level (none while muted)
    int lit = (int)lround(level_of(p) * 11);
    bool up = p->hover == CONTROL_OUT || p->pressed == CONTROL_OUT;
    for (int i = 0; i < 11; i++) {
        cairo_rectangle(cr, 874 + i * 9, LAYOUT_OUT_Y - 6, 7, 12);
        colour(cr, pal->ink, p->muted ? 0.12 : i < lit ? 0.95 : up ? 0.24 : 0.14);
        cairo_fill(cr);
    }
    toggle(cr, pal, 884, LAYOUT_MUTE.y + LAYOUT_MUTE.h / 2, p->muted ? "[x] MUTE" : "[ ] MUTE", p->muted,
                p->hover == CONTROL_MUTE || p->pressed == CONTROL_MUTE);
}

// --- the window and the column --------------------------------------------------------------

void paint_window(cairo_t *cr, const layout_t *l, look_t look) {
    const palette_t *pal = look_palette(look.color);
    cairo_save(cr);
    colour(cr, l->screen_only ? pal->glass : pal->back, 1);
    cairo_paint(cr);
    if (!l->screen_only) {
        // the screen's hairline
        box_t g = l->glass;
        cairo_rectangle(cr, g.x + 0.5, g.y + 0.5, g.w - 1, g.h - 1);
        colour(cr, pal->ink, 0.14);
        cairo_set_line_width(cr, 1);
        cairo_stroke(cr);
    }
    cairo_restore(cr);
}

void paint_column(cairo_t *cr, const layout_t *l, look_t look, const panel_t *p) {
    if (l->screen_only || l->column.w <= 0) {
        return;
    }
    const palette_t *pal = look_palette(look.color);
    cairo_save(cr);
    clip_box(cr, l->column);
    colour(cr, pal->back, 1);
    cairo_paint(cr);
    units(cr, l);
    labels(cr, pal);
    controls(cr, l, pal, p);
    paint_color(cr, pal, p);
    paint_meter(cr, pal, p);
    cairo_restore(cr);
}

// --- the screen ------------------------------------------------------------------------------

// the screen's pixels in the colour: norns draws in grey, its red is its level
static cairo_surface_t *lit_surface(const uint8_t *frame, const palette_t *pal) {
    static cairo_surface_t *s = NULL;
    if (s == NULL) {
        s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 128, 64);
    }
    cairo_surface_flush(s);
    uint8_t *out = cairo_image_surface_get_data(s);
    int stride = cairo_image_surface_get_stride(s);
    for (int y = 0; y < 64; y++) {
        const uint32_t *in = (const uint32_t *)(frame + y * 512);
        uint32_t *o = (uint32_t *)(out + y * stride);
        for (int x = 0; x < 128; x++) {
            double a = pow(((in[x] >> 16) & 0xff) / 255.0, 0.8);
            unsigned A = (unsigned)lround(a * 255);
            o[x] = A << 24 | (unsigned)lround(pal->ink[0] * A) << 16 | (unsigned)lround(pal->ink[1] * A) << 8 |
                   (unsigned)lround(pal->ink[2] * A);
        }
    }
    cairo_surface_mark_dirty(s);
    return s;
}

static void draw_pixels(cairo_t *cr, const layout_t *l, cairo_surface_t *s) {
    cairo_save(cr);
    cairo_translate(cr, l->sx, l->sy);
    cairo_scale(cr, l->pixel, l->pixel);
    cairo_set_source_surface(cr, s, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
    cairo_pattern_set_extend(cairo_get_source(cr), CAIRO_EXTEND_PAD);
    cairo_rectangle(cr, 0, 0, cairo_image_surface_get_width(s), cairo_image_surface_get_height(s));
    cairo_fill(cr);
    cairo_restore(cr);
}

// a message at the screen's bottom right: an inverted box
static void paint_message(cairo_t *cr, const layout_t *l, const palette_t *pal, const char *text) {
    cairo_save(cr);
    units(cr, l);
    // the glass's bottom right, in units
    double right = (l->glass.x + l->glass.w - l->x0) / l->unit, bottom = (l->glass.y + l->glass.h - l->y0) / l->unit;
    double glass_w = l->glass.w / l->unit;
    double margin = 14, h = 24, pad = 12;
    face(cr, 13, true);
    double w = advance(cr, text) + 2 * pad;
    if (w > glass_w - 2 * margin) {
        w = glass_w - 2 * margin;
    }
    double x = right - margin - w, y = bottom - margin - h;
    cairo_rectangle(cr, x, y, w, h);
    colour(cr, pal->ink, 0.92);
    cairo_fill(cr);
    cairo_rectangle(cr, x + pad - 4, y, w - 2 * pad + 8, h);
    cairo_clip(cr);
    colour(cr, pal->glass, 1);
    words(cr, x + pad, y + h / 2, text, LEFT);
    cairo_restore(cr);
}

void paint_screen(cairo_t *cr, const layout_t *l, look_t look, const uint8_t *frame, const char *message) {
    const palette_t *pal = look_palette(look.color);
    box_t g = l->glass;
    cairo_save(cr);
    // inside the hairline
    if (l->screen_only) {
        clip_box(cr, g);
    } else {
        clip_box(cr, (box_t){g.x + 1, g.y + 1, g.w - 2, g.h - 2});
    }
    colour(cr, pal->glass, 1);
    cairo_paint(cr);
    draw_pixels(cr, l, lit_surface(frame, pal));
    if (message != NULL && message[0] != '\0') {
        paint_message(cr, l, pal, message);
    }
    cairo_restore(cr);
}
