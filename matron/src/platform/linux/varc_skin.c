/*
 * varc_skin.c: see varc_skin.h. the leds and plate match the grid (vgrid_skin.c), so
 * both look like one family on the desk.
 */

#include <math.h>

#include "skin_theme.h"
#include "varc_skin.h"

#define MARGIN 18.0
#define EDGE 30.0
#define PITCH 190.0  // ring centre to ring centre
#define RING_R 72.0  // led circle
#define OUTER_R 82.0 // ring plus its glow
#define LED_R 3.3
#define KNOB_R 55.0

static double plate_w(int rings) {
    return 2 * EDGE + 2 * OUTER_R + (rings - 1) * PITCH;
}

static double plate_h(void) {
    return 2 * EDGE + 2 * OUTER_R;
}

void varc_skin_units(int rings, int *w, int *h) {
    *w = (int)ceil(plate_w(rings) + 2 * MARGIN);
    *h = (int)ceil(plate_h() + 2 * MARGIN);
}

void varc_skin_geom(int w, int h, int rings, varc_geom_t *g) {
    int uw, uh;
    varc_skin_units(rings, &uw, &uh);
    g->rings = rings;
    double sx = (double)w / uw, sy = (double)h / uh;
    g->s = sx < sy ? sx : sy;
    g->ox = (w - uw * g->s) / 2;
    g->oy = (h - uh * g->s) / 2;
}

// ring centre in units
static double ring_x(int n) {
    return MARGIN + EDGE + OUTER_R + n * PITCH;
}
static double ring_y(void) {
    return MARGIN + EDGE + OUTER_R;
}

int varc_skin_hit(const varc_geom_t *g, double x, double y) {
    double ux = (x - g->ox) / g->s, uy = (y - g->oy) / g->s;
    for (int n = 0; n < g->rings; n++) {
        if (hypot(ux - ring_x(n), uy - ring_y()) <= OUTER_R + 8) {
            return n;
        }
    }
    return -1;
}

void varc_skin_center(const varc_geom_t *g, int n, double *x, double *y) {
    *x = g->ox + ring_x(n) * g->s;
    *y = g->oy + ring_y() * g->s;
}

static void rounded_rect(cairo_t *cr, double x, double y, double w, double h, double r) {
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + w - r, y + r, r, -M_PI / 2, 0);
    cairo_arc(cr, x + w - r, y + h - r, r, 0, M_PI / 2);
    cairo_arc(cr, x + r, y + h - r, r, M_PI / 2, M_PI);
    cairo_arc(cr, x + r, y + r, r, M_PI, 3 * M_PI / 2);
    cairo_close_path(cr);
}

static void draw_plate(cairo_t *cr, int rings) {
    double w = plate_w(rings), h = plate_h();
    rounded_rect(cr, MARGIN, MARGIN, w, h, 14);
    flat_rgb(cr, FLAT_BODY, 1);
    cairo_fill(cr);
}

static void draw_ring(cairo_t *cr, int n, const uint8_t *leds, double scale) {
    double cx = ring_x(n), cy = ring_y();
    for (int x = 0; x < VARC_LEDS; x++) {
        double t = -M_PI / 2 + x * 2 * M_PI / VARC_LEDS;
        cairo_arc(cr, cx + cos(t) * RING_R, cy + sin(t) * RING_R, LED_R, 0, 2 * M_PI);
        flat_mix(cr, FLAT_LINE, FLAT_ACCENT, leds[x] / 15.0 * scale);
        cairo_fill(cr);
    }
}

static void draw_knob(cairo_t *cr, int n, double turns, int down) {
    double cx = ring_x(n), cy = ring_y() + (down ? 1.2 : 0);
    double r = KNOB_R;
    // a plain disc, a dot turning with it
    cairo_arc(cr, cx, cy, r, 0, 2 * M_PI);
    flat_rgb(cr, down ? FLAT_FACE_DOWN : FLAT_FACE, 1);
    cairo_fill(cr);
    double t = -M_PI / 2 + turns * 2 * M_PI;
    cairo_arc(cr, cx + cos(t) * (r - 12), cy + sin(t) * (r - 12), 4, 0, 2 * M_PI);
    flat_rgb(cr, FLAT_TEXT, 1);
    cairo_fill(cr);
}

void varc_skin_draw(cairo_t *cr, const varc_geom_t *g, int w, int h,
                    const uint8_t ring[VARC_RINGS][VARC_LEDS], int intensity, const double angle[VARC_RINGS],
                    int pressed) {
    cairo_save(cr);
    flat_rgb(cr, FLAT_BG, 1);
    cairo_rectangle(cr, 0, 0, w, h);
    cairo_fill(cr);
    cairo_translate(cr, g->ox, g->oy);
    cairo_scale(cr, g->s, g->s);
    draw_plate(cr, g->rings);
    double scale = (intensity < 0 ? 15 : intensity) / 15.0;
    for (int n = 0; n < g->rings; n++) {
        draw_ring(cr, n, ring[n], scale);
    }
    for (int n = 0; n < g->rings; n++) {
        draw_knob(cr, n, angle[n], (pressed >> n) & 1);
    }
    cairo_restore(cr);
}
