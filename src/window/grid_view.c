// The virtual grid's window: see grid_view.h.

#include "grid_view.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

// in pitches (one key and the gap after it): the margin round the keys, the strip under
// them for the switch, and a key's side
#define MARGIN 0.5
#define STRIP 1.5
#define KEY 0.8

// the desktop's points per pitch at the start
#define START_PITCH 36

static const int KEYS[GRID_SIZES][2] = {{8, 8}, {16, 8}, {16, 16}};
static const char *const NAME[GRID_SIZES] = {"64", "128", "256"};

void grid_size_keys(int size, int *cols, int *rows) {
    if (size < 0 || size >= GRID_SIZES) {
        size = GRID_128;
    }
    *cols = KEYS[size][0];
    *rows = KEYS[size][1];
}

const char *grid_size_name(int size) {
    return size >= 0 && size < GRID_SIZES ? NAME[size] : NAME[GRID_128];
}

int grid_size_read(const char *text) {
    if (text != NULL) {
        size_t n = strcspn(text, " \t\r\n");
        for (int s = 0; s < GRID_SIZES; s++) {
            if (n == strlen(NAME[s]) && strncmp(text, NAME[s], n) == 0) {
                return s;
            }
        }
    }
    return GRID_128;
}

void grid_view_start_size(int size, int *w, int *h) {
    int cols, rows;
    grid_size_keys(size, &cols, &rows);
    *w = (int)lround((cols + 2 * MARGIN) * START_PITCH);
    *h = (int)lround((rows + MARGIN + STRIP) * START_PITCH);
}

grid_view_t grid_view_fit(int size, int w, int h) {
    grid_view_t v = {.cols = 0};
    grid_size_keys(size, &v.cols, &v.rows);
    v.w = w;
    v.h = h;
    double across = v.cols + 2 * MARGIN, down = v.rows + MARGIN + STRIP;
    double a = w / across, b = h / down;
    v.pitch = a < b ? a : b;
    v.x0 = (w - v.cols * v.pitch) / 2;
    v.y0 = (h - down * v.pitch) / 2 + MARGIN * v.pitch;
    // the switch: three boxes side by side, centred under the keys
    double bw = 1.7 * v.pitch, bh = 0.7 * v.pitch, gap = 0.15 * v.pitch;
    double left = w / 2.0 - (GRID_SIZES * bw + (GRID_SIZES - 1) * gap) / 2;
    double top = v.y0 + (v.rows + 0.45) * v.pitch; // clear of the plate
    for (int s = 0; s < GRID_SIZES; s++) {
        v.sizes[s] = (box_t){(int)lround(left + s * (bw + gap)), (int)lround(top), (int)lround(bw), (int)lround(bh)};
    }
    return v;
}

bool grid_view_key(const grid_view_t *v, double x, double y, int *col, int *row) {
    if (v->pitch <= 0) {
        return false;
    }
    double c = floor((x - v->x0) / v->pitch), r = floor((y - v->y0) / v->pitch);
    if (c < 0 || r < 0 || c >= v->cols || r >= v->rows) {
        return false;
    }
    *col = (int)c;
    *row = (int)r;
    return true;
}

int grid_view_size_at(const grid_view_t *v, double x, double y) {
    for (int s = 0; s < GRID_SIZES; s++) {
        box_t b = v->sizes[s];
        if (x >= b.x && x < b.x + b.w && y >= b.y && y < b.y + b.h) {
            return s;
        }
    }
    return -1;
}

// --- drawing ---------------------------------------------------------------------------------

typedef struct {
    double r, g, b;
} rgb_t;

static rgb_t hex(unsigned v) {
    return (rgb_t){(v >> 16 & 0xff) / 255.0, (v >> 8 & 0xff) / 255.0, (v & 0xff) / 255.0};
}

static rgb_t from(const double c[3]) {
    return (rgb_t){c[0], c[1], c[2]};
}

static rgb_t mix(rgb_t a, rgb_t b, double f) {
    return (rgb_t){a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f};
}

static void use(cairo_t *cr, rgb_t c, double alpha) {
    cairo_set_source_rgba(cr, c.r, c.g, c.b, alpha);
}

// a box with round corners: a quarter circle at each, clockwise from the top right
static void rounded(cairo_t *cr, double x, double y, double w, double h, double r) {
    static const struct {
        bool right, bottom;
    } corner[4] = {{true, false}, {true, true}, {false, true}, {false, false}};
    cairo_new_sub_path(cr);
    for (int k = 0; k < 4; k++) {
        double from = (k - 1) * M_PI / 2;
        cairo_arc(cr, corner[k].right ? x + w - r : x + r, corner[k].bottom ? y + h - r : y + r, r, from,
                  from + M_PI / 2);
    }
    cairo_close_path(cr);
}

// how lit a key is, 0-1: its level, dimmed by the grid's brightness
static double lit(const mext_t *m, int col, int row) {
    return m->keys[row][col] / 15.0 * (m->brightness + 1) / 16.0;
}

// the colours of either look
typedef struct {
    rgb_t back, plate, edge, key, key_edge, light, held, latched, word, word_on, accent;
    bool term;
} colours_t;

static colours_t colours_of(look_t look) {
    if (look.term) {
        const palette_t *p = look_palette(look.palette);
        rgb_t ink = from(p->ink), glass = from(p->glass);
        return (colours_t){
            .back = from(p->back),
            .plate = glass,
            .edge = mix(glass, ink, 0.14),
            .key = glass,
            .key_edge = mix(glass, ink, 0.22),
            .light = ink,
            .held = ink,
            .latched = from(p->on),
            .word = mix(glass, ink, p->faint + 0.2),
            .word_on = from(p->on),
            .accent = from(p->on),
            .term = true,
        };
    }
    // NORNS: the window's greys, keys lit towards a warm amber
    return (colours_t){
        .back = hex(0x111214),
        .plate = hex(0x17181b),
        .edge = hex(0x222327),
        .key = hex(0x202125),
        .key_edge = hex(0x2c2e33),
        .light = hex(0xf0b562),
        .held = hex(0xc8cbd0),
        .latched = hex(0xa98a5c),
        .word = hex(0x80838a),
        .word_on = hex(0xc8cbd0),
        .accent = hex(0xa98a5c),
        .term = false,
    };
}

static void paint_keys(cairo_t *cr, const grid_view_t *v, const colours_t *c, const mext_t *lights,
                       const uint8_t held[MEXT_SIDE_MAX][MEXT_SIDE_MAX]) {
    double p = v->pitch, side = KEY * p, inset = (p - side) / 2;
    double radius = c->term ? 0 : side * 0.14;
    double line = p > 30 ? 2 : 1.5;
    for (int row = 0; row < v->rows; row++) {
        for (int col = 0; col < v->cols; col++) {
            double x = v->x0 + col * p + inset, y = v->y0 + row * p + inset;
            double f = lit(lights, col, row);
            if (radius > 0) {
                rounded(cr, x, y, side, side, radius);
            } else {
                cairo_rectangle(cr, x + 0.5, y + 0.5, side - 1, side - 1);
            }
            use(cr, mix(c->key, c->light, f), 1);
            cairo_fill_preserve(cr);
            uint8_t h = held[row][col];
            if (h & GRID_LATCHED) {
                use(cr, c->latched, 1);
                cairo_set_line_width(cr, line);
            } else if (h & GRID_HELD) {
                use(cr, c->held, 1);
                cairo_set_line_width(cr, line);
            } else {
                use(cr, c->key_edge, 1);
                cairo_set_line_width(cr, 1);
            }
            cairo_stroke(cr);
            if (h & GRID_LATCHED) {
                // a dot in the corner: down without the mouse
                cairo_arc(cr, x + side - side * 0.18, y + side * 0.18, side * 0.07, 0, 2 * M_PI);
                use(cr, c->latched, 1);
                cairo_fill(cr);
            }
        }
    }
}

static void paint_switch(cairo_t *cr, const grid_view_t *v, const colours_t *c, int size, int hover) {
    cairo_select_font_face(cr, c->term ? "DejaVu Sans Mono" : "sans-serif", CAIRO_FONT_SLANT_NORMAL,
                           CAIRO_FONT_WEIGHT_BOLD);
    cairo_set_font_size(cr, v->pitch * 0.34);
    cairo_text_extents_t cap;
    cairo_text_extents(cr, "8", &cap);
    for (int s = 0; s < GRID_SIZES; s++) {
        box_t b = v->sizes[s];
        bool chosen = s == size, up = s == hover;
        char text[16];
        if (c->term) {
            snprintf(text, sizeof text, chosen ? "[%s]" : " %s ", grid_size_name(s));
        } else {
            snprintf(text, sizeof text, "%s", grid_size_name(s));
        }
        if (up && !c->term) {
            rounded(cr, b.x, b.y, b.w, b.h, 4);
            cairo_set_source_rgba(cr, 1, 1, 1, 0.035);
            cairo_fill(cr);
        }
        cairo_text_extents_t ext;
        cairo_text_extents(cr, text, &ext);
        double tx = round(b.x + (b.w - ext.x_advance) / 2), ty = round(b.y + b.h / 2 - cap.y_bearing / 2);
        use(cr, chosen ? c->word_on : c->word, chosen || up ? 1 : 0.9);
        cairo_move_to(cr, tx, ty);
        cairo_show_text(cr, text);
        if (chosen && !c->term) {
            use(cr, c->accent, 1);
            cairo_rectangle(cr, tx, round(b.y + b.h - 4), ext.x_advance, 1.5);
            cairo_fill(cr);
        }
    }
}

void grid_view_paint(cairo_t *cr, const grid_view_t *v, look_t look, const mext_t *lights,
                     const uint8_t held[MEXT_SIDE_MAX][MEXT_SIDE_MAX], int size, int hover) {
    colours_t c = colours_of(look);
    cairo_save(cr);
    use(cr, c.back, 1);
    cairo_paint(cr);
    // the plate round the keys
    double p = v->pitch, pad = 0.25 * p;
    double px = v->x0 - pad, py = v->y0 - pad, pw = v->cols * p + 2 * pad, ph = v->rows * p + 2 * pad;
    if (c.term) {
        cairo_rectangle(cr, round(px) + 0.5, round(py) + 0.5, round(pw) - 1, round(ph) - 1);
    } else {
        rounded(cr, px, py, pw, ph, 0.2 * p);
    }
    use(cr, c.plate, 1);
    cairo_fill_preserve(cr);
    use(cr, c.edge, 1);
    cairo_set_line_width(cr, 1);
    cairo_stroke(cr);
    paint_keys(cr, v, &c, lights, held);
    paint_switch(cr, v, &c, size, hover);
    cairo_restore(cr);
}
