// the virtual arc's window (src/window/arc_view.c): where its knobs are, and drawing it in
// every look. built and run by linux/tests/run.sh; with a folder, it also draws the window
// there as PNG files to look at:  arc_view_test [folder]

#include <cairo.h>
#include <math.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>

#include "arc_view.h"

static int fails = 0;

static void expect(bool ok, const char *what, ...) {
    if (ok) {
        return;
    }
    va_list args;
    va_start(args, what);
    fputs("FAIL ", stdout);
    vprintf(what, args);
    fputc('\n', stdout);
    va_end(args);
    fails++;
}

static void places(int w, int h) {
    arc_view_t v = arc_view_fit(w, h);
    expect(v.cell > 0, "%dx%d: knobs have a size", w, h);
    for (int knob = 0; knob < ARC_KNOBS; knob++) {
        int n = knob;
        double x, y;
        arc_view_centre(&v, n, &x, &y);
        expect(x > 0 && x < w && y > 0 && y < h, "%dx%d: knob %d in the window", w, h, n);
        expect(arc_view_ring_at(&v, x, y) == n, "%dx%d: knob %d by its middle", w, h, n);
        // its ring is part of it
        expect(arc_view_ring_at(&v, x, y - 0.42 * v.cell) == n, "%dx%d: knob %d by its ring", w, h, n);
        if (n > 0) {
            // halfway between two knobs, out at the edge of their squares: neither
            expect(arc_view_ring_at(&v, x - v.cell / 2, y - 0.49 * v.cell) == -1, "%dx%d: between %d and %d", w, h,
                   n - 1, n);
        }
    }
    expect(arc_view_ring_at(&v, 1, 1) == -1, "%dx%d: the corner", w, h);
}

static void geometry(void) {
    int w, h;
    arc_view_start_size(&w, &h);
    expect(w == 675 && h == 225, "starts 675 x 225 (%d x %d)", w, h);
    arc_view_t v = arc_view_fit(w, h);
    expect(fabs(v.cell - 150) < 0.01, "150-point squares at the start (%g)", v.cell);
    places(w, h);
    places(w * 2, h * 2);
    places(w * 3, h);
    places(w, h * 3);
}

static int bright(cairo_surface_t *s, double x, double y) {
    const unsigned char *data = cairo_image_surface_get_data(s);
    int stride = cairo_image_surface_get_stride(s);
    unsigned v = *(const unsigned *)(data + (int)y * stride + (int)x * 4);
    int r = v >> 16 & 0xff, g = v >> 8 & 0xff, b = v & 0xff;
    return r > g ? (r > b ? r : b) : (g > b ? g : b);
}

// light i of ring n: the middle of its piece of the ring
static void light_at(const arc_view_t *v, int n, int i, double *x, double *y) {
    double cx, cy, a = -M_PI / 2 + (i + 0.5) * 2 * M_PI / 64;
    arc_view_centre(v, n, &cx, &cy);
    *x = cx + cos(a) * 0.40 * v->cell;
    *y = cy + sin(a) * 0.40 * v->cell;
}

static void draw(const char *dir, const char *name, double scale, look_t look) {
    int w, h;
    arc_view_start_size(&w, &h);
    w = (int)(w * scale);
    h = (int)(h * scale);
    arc_view_t v = arc_view_fit(w, h);
    mext_t lights;
    mext_init(&lights, "monome arc virtual", 0, 0, ARC_KNOBS);
    for (int i = 0; i < 64; i++) {
        lights.ring[0][i] = (unsigned char)(i / 4); // a ramp round knob 0
    }
    lights.ring[2][0] = 15;
    double turns[ARC_KNOBS] = {0, 0.25, 0.5, 0.875};

    cairo_surface_t *picture = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(picture);
    arc_view_paint(cr, &v, look, &lights, turns, 1 << 3);
    expect(cairo_status(cr) == CAIRO_STATUS_SUCCESS, "%s: cairo %s", name, cairo_status_to_string(cairo_status(cr)));
    cairo_surface_flush(picture);
    double x, y;
    light_at(&v, 2, 0, &x, &y);
    int lit = bright(picture, x, y);
    light_at(&v, 2, 32, &x, &y);
    int dark = bright(picture, x, y);
    light_at(&v, 0, 32, &x, &y);
    int half = bright(picture, x, y);
    expect(lit > 180 && dark < 70, "%s: a lit light (%d) and an unlit one (%d)", name, lit, dark);
    expect(half > dark && half < lit, "%s: a middle level in between (%d)", name, half);
    // the pushed knob (3) is lighter inside than one not pushed (1), away from their marks
    double cx, cy;
    arc_view_centre(&v, 3, &cx, &cy);
    int pushed = bright(picture, cx, cy + 0.12 * v.cell);
    arc_view_centre(&v, 1, &cx, &cy);
    int idle = bright(picture, cx, cy + 0.12 * v.cell);
    expect(pushed > idle, "%s: a pushed knob shows (%d against %d)", name, pushed, idle);
    // knob 1's mark points right (a quarter turn), knob 2's down
    arc_view_centre(&v, 1, &cx, &cy);
    expect(bright(picture, cx + 0.16 * v.cell, cy) > 120, "%s: knob 1's mark at a quarter turn", name);
    arc_view_centre(&v, 2, &cx, &cy);
    expect(bright(picture, cx, cy + 0.16 * v.cell) > 120, "%s: knob 2's mark at half a turn", name);
    if (dir != NULL) {
        char path[512];
        snprintf(path, sizeof path, "%s/arc_%s.png", dir, name);
        expect(cairo_surface_write_to_png(picture, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    }
    cairo_destroy(cr);
    cairo_surface_destroy(picture);
}

int main(int argc, char **argv) {
    const char *dir = argc > 1 ? argv[1] : NULL;
    geometry();
    draw(dir, "norns", 1, look_default());
    draw(dir, "norns_big", 2, look_default());
    for (int p = 0; p < PALETTES; p++) {
        char name[40];
        snprintf(name, sizeof name, "term_%s", look_palette_name(p));
        draw(dir, name, 1, (look_t){true, p, true});
    }
    printf(fails ? "arc view: %d failed\n" : "arc view: ok\n", fails);
    return fails != 0;
}
