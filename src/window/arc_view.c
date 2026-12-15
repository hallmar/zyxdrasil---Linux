// The virtual arc's window: see arc_view.h.

#include "arc_view.h"

#include <math.h>

// in squares: the margin round the row; the ring's radius, its lights' depth, the knob's
// radius; how far round a knob the mouse still finds it
#define EDGE 0.25
#define RING 0.40
#define LIGHT 0.07
#define KNOB 0.25
#define REACH 0.47

// the desktop's points per square at the start
#define START_CELL 150

void arc_view_start_size(int *w, int *h) {
    *w = (int)lround((ARC_KNOBS + 2 * EDGE) * START_CELL);
    *h = (int)lround((1 + 2 * EDGE) * START_CELL);
}

arc_view_t arc_view_fit(int w, int h) {
    arc_view_t v = {.w = w, .h = h};
    double a = w / (ARC_KNOBS + 2 * EDGE), b = h / (1 + 2 * EDGE);
    v.cell = a < b ? a : b;
    v.x0 = (w - ARC_KNOBS * v.cell) / 2;
    v.y0 = (h - v.cell) / 2;
    return v;
}

void arc_view_centre(const arc_view_t *v, int ring, double *x, double *y) {
    *x = v->x0 + (ring + 0.5) * v->cell;
    *y = v->y0 + 0.5 * v->cell;
}

int arc_view_ring_at(const arc_view_t *v, double x, double y) {
    // the square it is in, then whether it is near enough that square's knob
    int knob = (int)floor((x - v->x0) / v->cell);
    if (knob < 0 || knob >= ARC_KNOBS) {
        return -1;
    }
    double cx, cy;
    arc_view_centre(v, knob, &cx, &cy);
    return hypot(x - cx, y - cy) <= REACH * v->cell ? knob : -1;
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

static void use(cairo_t *cr, rgb_t c) {
    cairo_set_source_rgb(cr, c.r, c.g, c.b);
}

typedef struct {
    rgb_t back, dark, light, knob, knob_edge, mark, pushed;
    bool term;
} colours_t;

static colours_t colours_of(look_t look) {
    if (look.term) {
        const palette_t *p = look_palette(look.palette);
        rgb_t ink = from(p->ink), glass = from(p->glass);
        return (colours_t){
            .back = from(p->back),
            .dark = mix(glass, ink, 0.12),
            .light = ink,
            .knob = glass,
            .knob_edge = mix(glass, ink, 0.4),
            .mark = ink,
            .pushed = mix(glass, from(p->on), 0.35),
            .term = true,
        };
    }
    // NORNS: the window's greys, lights towards the grid's warm amber
    return (colours_t){
        .back = hex(0x111214),
        .dark = hex(0x222327),
        .light = hex(0xf0b562),
        .knob = hex(0x1c1d21),
        .knob_edge = hex(0x3c3e43),
        .mark = hex(0xc8cbd0),
        .pushed = hex(0x3a3328),
        .term = false,
    };
}

static void paint_ring(cairo_t *cr, const arc_view_t *v, const colours_t *c, const mext_t *lights, int n,
                       double turn, bool pushed) {
    double cx, cy, s = v->cell;
    arc_view_centre(v, n, &cx, &cy);
    // 64 lights, each a short piece of the ring with a gap after it; light 0 at the top
    double step = 2 * M_PI / MEXT_RING_LIGHTS, gap = c->term ? 0.30 : 0.18;
    cairo_set_line_width(cr, LIGHT * s);
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
    double bright = (lights->brightness + 1) / 16.0;
    for (int i = 0; i < MEXT_RING_LIGHTS; i++) {
        double start = -M_PI / 2 + i * step;
        cairo_new_path(cr);
        cairo_arc(cr, cx, cy, RING * s, start + step * gap / 2, start + step * (1 - gap / 2));
        int level = n < lights->rings ? lights->ring[n][i] : 0;
        use(cr, mix(c->dark, c->light, level / 15.0 * bright));
        cairo_stroke(cr);
    }
    // the knob, and its mark: where it has turned to
    cairo_new_path(cr);
    cairo_arc(cr, cx, cy, KNOB * s, 0, 2 * M_PI);
    use(cr, pushed ? c->pushed : c->knob);
    cairo_fill_preserve(cr);
    use(cr, c->knob_edge);
    cairo_set_line_width(cr, s > 120 ? 2 : 1.5);
    cairo_stroke(cr);
    double a = -M_PI / 2 + 2 * M_PI * (turn - floor(turn));
    cairo_move_to(cr, cx + cos(a) * KNOB * s * 0.45, cy + sin(a) * KNOB * s * 0.45);
    cairo_line_to(cr, cx + cos(a) * KNOB * s * 0.85, cy + sin(a) * KNOB * s * 0.85);
    cairo_set_line_cap(cr, c->term ? CAIRO_LINE_CAP_SQUARE : CAIRO_LINE_CAP_ROUND);
    cairo_set_line_width(cr, s > 120 ? 3 : 2);
    use(cr, c->mark);
    cairo_stroke(cr);
}

void arc_view_paint(cairo_t *cr, const arc_view_t *v, look_t look, const mext_t *lights,
                    const double turns[ARC_KNOBS], int pushed) {
    colours_t c = colours_of(look);
    cairo_save(cr);
    use(cr, c.back);
    cairo_paint(cr);
    for (int knob = 0; knob < ARC_KNOBS; knob++) {
        paint_ring(cr, v, &c, lights, knob, turns[knob], (pushed >> knob & 1) != 0);
    }
    cairo_restore(cr);
}
