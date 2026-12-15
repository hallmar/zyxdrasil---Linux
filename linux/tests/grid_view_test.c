// the virtual grid's window (src/window/grid_view.c): its sizes, where its keys and the size
// switch are, and drawing it in every look. built and run by linux/tests/run.sh; with a
// folder, it also draws the window there as PNG files to look at:  grid_view_test [folder]

#include <cairo.h>
#include <math.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

#include "grid_view.h"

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

static void sizes(void) {
    expect(grid_size_read("64\n") == GRID_64, "64 read");
    expect(grid_size_read("256") == GRID_256, "256 read");
    expect(grid_size_read("128") == GRID_128, "128 read");
    expect(grid_size_read("1280") == GRID_128 && grid_size_read("x") == GRID_128 && grid_size_read(NULL) == GRID_128,
           "anything else reads as 128");
    int cols, rows;
    grid_size_keys(GRID_64, &cols, &rows);
    expect(cols == 8 && rows == 8, "64: 8 x 8");
    grid_size_keys(GRID_128, &cols, &rows);
    expect(cols == 16 && rows == 8, "128: 16 x 8");
    grid_size_keys(GRID_256, &cols, &rows);
    expect(cols == 16 && rows == 16, "256: 16 x 16");
    expect(strcmp(grid_size_name(GRID_256), "256") == 0, "256's name");
}

// the middle of a key's square, in device pixels
static double key_x(const grid_view_t *v, int col) {
    return v->x0 + (col + 0.5) * v->pitch;
}

static double key_y(const grid_view_t *v, int row) {
    return v->y0 + (row + 0.5) * v->pitch;
}

static void places(int size, int w, int h) {
    grid_view_t v = grid_view_fit(size, w, h);
    int col, row;
    expect(v.pitch > 0, "%dx%d: keys have a size", w, h);
    // every key is where it is drawn, and inside the window
    for (int r = 0; r < v.rows; r++) {
        for (int c = 0; c < v.cols; c++) {
            bool hit = grid_view_key(&v, key_x(&v, c), key_y(&v, r), &col, &row);
            expect(hit && col == c && row == r, "%dx%d: key %d,%d", w, h, c, r);
        }
    }
    expect(v.x0 >= 0 && v.x0 + v.cols * v.pitch <= w + 0.01, "%dx%d: the keys fit across", w, h);
    expect(!grid_view_key(&v, v.x0 - 1, key_y(&v, 0), &col, &row), "%dx%d: left of the keys", w, h);
    expect(!grid_view_key(&v, key_x(&v, 0), v.y0 + v.rows * v.pitch + 1, &col, &row), "%dx%d: under the keys", w, h);
    // the switch: under the keys, inside the window, one box each
    for (int s = 0; s < GRID_SIZES; s++) {
        box_t b = v.sizes[s];
        expect(b.y > v.y0 + v.rows * v.pitch && b.y + b.h <= h && b.x >= 0 && b.x + b.w <= w, "%dx%d: size %d's box",
               w, h, s);
        expect(grid_view_size_at(&v, b.x + b.w / 2.0, b.y + b.h / 2.0) == s, "%dx%d: size %d by its box", w, h, s);
        expect(!grid_view_key(&v, b.x + b.w / 2.0, b.y + b.h / 2.0, &col, &row), "%dx%d: size %d isn't a key", w, h,
               s);
    }
    expect(grid_view_size_at(&v, key_x(&v, 0), key_y(&v, 0)) == -1, "%dx%d: a key isn't a size", w, h);
}

static void geometry(void) {
    int w, h;
    grid_view_start_size(GRID_128, &w, &h);
    expect(w == 612 && h == 360, "128 starts 612 x 360 (%d x %d)", w, h);
    for (int s = 0; s < GRID_SIZES; s++) {
        grid_view_start_size(s, &w, &h);
        grid_view_t v = grid_view_fit(s, w, h);
        expect(fabs(v.pitch - 36) < 0.01, "size %d starts with 36-point keys (%g)", s, v.pitch);
        places(s, w, h);
        places(s, w * 2, h * 2); // a HiDPI screen
        places(s, w * 3, h);     // wide: as tall as it can be, in the middle
        places(s, w, h * 3);
    }
    grid_view_t wide = grid_view_fit(GRID_128, 1836, 360);
    expect(fabs(wide.pitch - 36) < 0.01 && fabs(wide.x0 - (1836 - 16 * 36) / 2.0) < 0.01, "wide: in the middle");
}

// the brightest of a pixel's colours
static int bright(cairo_surface_t *s, double x, double y) {
    const uint8_t *data = cairo_image_surface_get_data(s);
    int stride = cairo_image_surface_get_stride(s);
    uint32_t v = *(const uint32_t *)(data + (int)y * stride + (int)x * 4);
    int r = v >> 16 & 0xff, g = v >> 8 & 0xff, b = v & 0xff;
    return r > g ? (r > b ? r : b) : (g > b ? g : b);
}

static void draw(const char *dir, const char *name, int size, double scale, look_t look) {
    int w, h;
    grid_view_start_size(size, &w, &h);
    w = (int)(w * scale);
    h = (int)(h * scale);
    grid_view_t v = grid_view_fit(size, w, h);
    mext_t lights;
    mext_init(&lights, "virtual grid", v.cols, v.rows, 0);
    // a ramp of levels along row 0, a full key at the far corner
    for (int c = 0; c < v.cols; c++) {
        lights.keys[0][c] = (uint8_t)(c * 15 / (v.cols - 1));
    }
    lights.keys[v.rows - 1][v.cols - 1] = 15;
    uint8_t held[MEXT_SIDE_MAX][MEXT_SIDE_MAX] = {{0}};
    held[1][1] = GRID_HELD;
    held[1][2] = GRID_LATCHED;
    held[2][3] = GRID_LATCHED | GRID_HELD;

    cairo_surface_t *picture = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(picture);
    grid_view_paint(cr, &v, look, &lights, (const uint8_t(*)[MEXT_SIDE_MAX])held, size, GRID_256);
    expect(cairo_status(cr) == CAIRO_STATUS_SUCCESS, "%s: cairo %s", name, cairo_status_to_string(cairo_status(cr)));
    cairo_surface_flush(picture);
    int lit = bright(picture, key_x(&v, v.cols - 1), key_y(&v, v.rows - 1));
    int dark = bright(picture, key_x(&v, 0), key_y(&v, v.rows - 1));
    int half = bright(picture, key_x(&v, v.cols / 2), key_y(&v, 0));
    expect(lit > 180 && dark < 60, "%s: a lit key (%d) and an unlit one (%d)", name, lit, dark);
    expect(half > dark && half < lit, "%s: a middle level in between (%d)", name, half);
    // the latched key's edge stands out from an idle key's
    double edge = v.pitch * 0.1; // on a key's outline
    int latched = bright(picture, v.x0 + 2 * v.pitch + edge, key_y(&v, 1));
    int idle = bright(picture, v.x0 + 4 * v.pitch + edge, key_y(&v, 1));
    expect(latched > idle + 40, "%s: a latched key shows (%d against %d)", name, latched, idle);
    // the 256 under the mouse, and the chosen size: some text in their boxes
    for (int s = 0; s < GRID_SIZES; s++) {
        box_t b = v.sizes[s];
        int most = 0;
        for (int y = b.y; y < b.y + b.h; y++) {
            for (int x = b.x; x < b.x + b.w; x++) {
                int k = bright(picture, x, y);
                most = k > most ? k : most;
            }
        }
        expect(most > 90, "%s: size %d's name is drawn (%d)", name, s, most);
    }
    if (dir != NULL) {
        char path[512];
        snprintf(path, sizeof path, "%s/grid_%s.png", dir, name);
        expect(cairo_surface_write_to_png(picture, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    }
    cairo_destroy(cr);
    cairo_surface_destroy(picture);
}

static void drawing(const char *dir) {
    draw(dir, "norns_128", GRID_128, 1, look_default());
    draw(dir, "norns_64", GRID_64, 2, look_default());
    draw(dir, "norns_256", GRID_256, 1, look_default());
    for (int p = 0; p < PALETTES; p++) {
        char name[40];
        snprintf(name, sizeof name, "term_%s", look_palette_name(p));
        draw(dir, name, p == 2 ? GRID_256 : GRID_128, p == 1 ? 2 : 1, (look_t){true, p, true});
    }
}

int main(int argc, char **argv) {
    sizes();
    geometry();
    drawing(argc > 1 ? argv[1] : NULL);
    printf(fails ? "grid view: %d failed\n" : "grid view: ok\n", fails);
    return fails != 0;
}
