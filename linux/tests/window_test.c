// the window's layout, looks and drawing (src/window: layout.c, look.c, paint.c).
// built and run by linux/tests/run.sh; with a folder, it also draws the window there as
// PNG files to look at:  window_test [folder]

#include <cairo.h>
#include <math.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

#include "layout.h"
#include "look.h"
#include "paint.h"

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

// a point in units, in device pixels
static double dx(const layout_t *l, double u) {
    return l->x0 + u * l->unit;
}
static double dy(const layout_t *l, double u) {
    return l->y0 + u * l->unit;
}

static void layout_sizes(void) {
    static const int sizes[][2] = {{1000, 440}, {2000, 880}, {1920, 1080}, {640, 480}, {333, 146}, {3000, 600}};
    for (size_t n = 0; n < sizeof sizes / sizeof sizes[0]; n++) {
        int w = sizes[n][0], h = sizes[n][1];
        layout_t l = layout_fit(w, h, false);
        // the screen: whole device pixels, inside its glass, inside the window
        expect(l.pixel >= 1, "%dx%d: pixel %d", w, h, l.pixel);
        expect(l.sx >= l.glass.x && l.sy >= l.glass.y && l.sx + 128 * l.pixel <= l.glass.x + l.glass.w &&
                   l.sy + 64 * l.pixel <= l.glass.y + l.glass.h,
               "%dx%d: the screen leaves its glass", w, h);
        expect(l.glass.x >= 0 && l.glass.y >= 0 && l.glass.x + l.glass.w <= w && l.glass.y + l.glass.h <= h,
               "%dx%d: the glass leaves the window", w, h);
        expect(l.column.x >= l.glass.x + l.glass.w && l.column.x + l.column.w <= w, "%dx%d: the column", w, h);
        // as large as fits: one more device pixel per screen pixel would not
        int more = l.pixel + 1;
        expect(128 * more > l.glass.w || 64 * more > l.glass.h, "%dx%d: the screen could be larger", w, h);

        // every control's middle finds it
        for (int i = 0; i < 3; i++) {
            control_t c = layout_hit(&l, dx(&l, LAYOUT_KEY[i].x), dy(&l, LAYOUT_KEY[i].y));
            expect(c == CONTROL_K1 + i, "%dx%d: K%d finds %d", w, h, i + 1, c);
            c = layout_hit(&l, dx(&l, LAYOUT_KNOB[i].x), dy(&l, LAYOUT_KNOB[i].y));
            expect(c == CONTROL_E1 + i, "%dx%d: E%d finds %d", w, h, i + 1, c);
            // and its edge
            c = layout_hit(&l, dx(&l, LAYOUT_KNOB[i].x + LAYOUT_KNOB_R), dy(&l, LAYOUT_KNOB[i].y));
            expect(c == CONTROL_E1 + i, "%dx%d: E%d's edge finds %d", w, h, i + 1, c);
        }
        // the toggles: GRID and ARC only in a debug build (l.devices); then INPUT and PLUGIN
        // sit lower, and where GRID and ARC were is nothing
        for (int devices = 0; devices < 2; devices++) {
            layout_t t = l;
            t.devices = devices;
            for (int i = 0; i < 4; i++) {
                rect_t r;
                bool there = layout_toggle(&t, i, &r);
                expect(there == (i >= 2 || devices), "%dx%d: toggle %d there (devices %d)", w, h, i, devices);
                if (there) {
                    control_t c = layout_hit(&t, dx(&t, r.x + r.w / 2), dy(&t, r.y + r.h / 2));
                    expect(c == CONTROL_GRID + i, "%dx%d: toggle %d finds %d (devices %d)", w, h, i, c, devices);
                    expect(r.y > LAYOUT_RULE_Y[0] && r.y + r.h < LAYOUT_RULE_Y[1], "%dx%d: toggle %d between the rules",
                           w, h, i);
                }
                if (!devices && i < 2) {
                    rect_t was = LAYOUT_TOGGLE[i];
                    control_t c = layout_hit(&t, dx(&t, was.x + was.w / 2), dy(&t, was.y + 2));
                    expect(c != CONTROL_GRID + i, "%dx%d: no toggle %d without the devices", w, h, i);
                }
            }
        }
        control_t c = layout_hit(&l, dx(&l, (LAYOUT_OUT_X0 + LAYOUT_OUT_X1) / 2), dy(&l, LAYOUT_OUT_Y));
        expect(c == CONTROL_OUT, "%dx%d: OUT finds %d", w, h, c);
        c = layout_hit(&l, dx(&l, LAYOUT_MUTE.x + LAYOUT_MUTE.w / 2), dy(&l, LAYOUT_MUTE.y + LAYOUT_MUTE.h / 2));
        expect(c == CONTROL_MUTE, "%dx%d: MUTE finds %d", w, h, c);
        c = layout_hit(&l, dx(&l, LAYOUT_COLOR.x + LAYOUT_COLOR.w / 2), dy(&l, LAYOUT_COLOR.y + LAYOUT_COLOR.h / 2));
        expect(c == CONTROL_COLOR, "%dx%d: COLOR finds %d", w, h, c);
        // the audio meter, at both ends of its line, and E1 just under it is still E1
        c = layout_hit(&l, dx(&l, LAYOUT_METER.x + 4), dy(&l, LAYOUT_METER.y + LAYOUT_METER.h / 2));
        expect(c == CONTROL_METER, "%dx%d: the meter's left (DSP) finds %d", w, h, c);
        c = layout_hit(&l, dx(&l, LAYOUT_METER.x + LAYOUT_METER.w - 4), dy(&l, LAYOUT_METER.y + LAYOUT_METER.h / 2));
        expect(c == CONTROL_METER, "%dx%d: the meter's right (DROP) finds %d", w, h, c);
        c = layout_hit(&l, dx(&l, LAYOUT_KNOB[0].x), dy(&l, LAYOUT_KNOB[0].y - LAYOUT_KNOB_R - 4));
        expect(c == CONTROL_E1, "%dx%d: just over E1 finds %d", w, h, c);
        // nothing on the screen, in the corners or between the groups
        expect(layout_hit(&l, l.sx + 10, l.sy + 10) == CONTROL_NONE, "%dx%d: the screen is a control", w, h);
        expect(layout_hit(&l, 0, 0) == CONTROL_NONE, "%dx%d: the corner is a control", w, h);
        expect(layout_hit(&l, dx(&l, 910), dy(&l, LAYOUT_RULE_Y[0])) == CONTROL_NONE, "%dx%d: the rule", w, h);

        // the wheel: over the screen by thirds, over the column the nearest knob
        int third = l.glass.w / 3;
        expect(layout_wheel_encoder(&l, l.glass.x + 5, l.sy + 5) == 1, "%dx%d: wheel left", w, h);
        expect(layout_wheel_encoder(&l, l.glass.x + third + third / 2, l.sy + 5) == 2, "%dx%d: wheel middle", w, h);
        expect(layout_wheel_encoder(&l, l.glass.x + l.glass.w - 5, l.sy + 5) == 3, "%dx%d: wheel right", w, h);
        expect(layout_wheel_encoder(&l, dx(&l, 900), dy(&l, 120)) == 2, "%dx%d: wheel column", w, h);
        expect(layout_wheel_encoder(&l, dx(&l, 900), dy(&l, 400)) == 3, "%dx%d: wheel column, low", w, h);

        // the OUT slider: its ends are 0 and 1, and beyond them too
        expect(fabs(layout_out_value(&l, dx(&l, LAYOUT_OUT_X0))) < 1e-9, "%dx%d: OUT 0", w, h);
        expect(fabs(layout_out_value(&l, dx(&l, LAYOUT_OUT_X1)) - 1) < 1e-9, "%dx%d: OUT 1", w, h);
        expect(layout_out_value(&l, 0) == 0 && layout_out_value(&l, w) == 1, "%dx%d: OUT beyond", w, h);

        // the screen alone: as large as fits with a border of 5% on each side, no controls
        layout_t s = layout_fit(w, h, true);
        int bx = (int)lround(w * 0.05), by = (int)lround(h * 0.05);
        int room = (w - 2 * bx) / 128 < (h - 2 * by) / 64 ? (w - 2 * bx) / 128 : (h - 2 * by) / 64;
        expect(s.pixel == (room < 1 ? 1 : room), "%dx%d: screen only %d", w, h, s.pixel);
        if (room >= 1) {
            expect(s.sx >= bx && s.sx + 128 * s.pixel <= w - bx && s.sy >= by && s.sy + 64 * s.pixel <= h - by,
                   "%dx%d: screen only without its border", w, h);
        }
        expect(s.column.w == 0, "%dx%d: screen only has a column", w, h);
        expect(layout_hit(&s, dx(&s, LAYOUT_KEY[0].x), dy(&s, LAYOUT_KEY[0].y)) == CONTROL_NONE,
               "%dx%d: screen only has K1", w, h);
        expect(layout_wheel_encoder(&s, 1, 1) == 1 && layout_wheel_encoder(&s, w - 1, 1) == 3,
               "%dx%d: screen only wheel", w, h);
    }
    // 1000 x 440: 6 device pixels for each of the screen's
    layout_t l = layout_fit(1000, 440, false);
    expect(l.pixel == 6, "1000x440: pixel %d", l.pixel);
}

static void looks(void) {
    char text[80];
    expect(look_default().color == COLOR_WHITE, "the default");
    for (int c = 0; c < COLORS; c++) {
        look_write((look_t){c}, text, sizeof text);
        expect(look_read(text).color == c, "round trip: %s", text);
    }
    look_write((look_t){COLOR_ORANGE}, text, sizeof text);
    expect(strcmp(text, "color orange\n") == 0, "the line: %s", text);
    // a damaged or strange file: the default, and what can be read of it
    expect(look_read("").color == COLOR_WHITE, "empty");
    expect(look_read(NULL).color == COLOR_WHITE, "none");
    expect(look_read("color purple size 7").color == COLOR_WHITE, "nonsense");
    expect(look_read("size 7 color blue").color == COLOR_BLUE, "partly");
    expect(look_read("color green color").color == COLOR_GREEN, "cut short");
    // a .look from before: the nearest colour
    expect(look_read("look term palette amber glow 1\n").color == COLOR_ORANGE, "old TERM amber");
    expect(look_read("look term palette green glow 0\n").color == COLOR_GREEN, "old TERM green");
    expect(look_read("look term palette modern glow 1\n").color == COLOR_WHITE, "old TERM modern");
    expect(look_read("look norns palette amber glow 1\n").color == COLOR_WHITE, "old NORNS");
    expect(look_color_find("blue") == COLOR_BLUE && look_color_find("BLUE") == -1 && look_color_find("amber") == -1 &&
               look_color_find(NULL) == -1,
           "find");
    expect(strcmp(look_color_name(99), "white") == 0 && strcmp(look_color_name(-1), "white") == 0, "name");
    // COLOR and F12: white, orange, green, blue, and white again
    look_t l = look_default();
    static const int order[] = {COLOR_ORANGE, COLOR_GREEN, COLOR_BLUE, COLOR_WHITE};
    for (int i = 0; i < 4; i++) {
        l = look_next(l);
        expect(l.color == order[i], "next %d: %s", i, look_color_name(l.color));
    }
    expect(look_next((look_t){42}).color == COLOR_ORANGE, "next from nonsense");
}

// a frame like Zyxdrasil's tracker: a row of lit tabs, rows of dashes, a cursor box, and a
// grey block at 100,40 - 119,59
static void fake_frame(uint8_t *frame) {
    memset(frame, 0, 64 * 512);
    for (int y = 0; y < 64; y++) {
        uint32_t *row = (uint32_t *)(frame + y * 512);
        for (int x = 0; x < 128; x++) {
            int level = 0;
            if (y >= 2 && y < 9 && x >= 12 && x % 13 < 10 && x < 90) {
                level = 12; // the tabs
            } else if (y > 12 && y % 8 == 0 && x >= 12 && x % 13 < 8 && x < 90) {
                level = 15; // the dashes
            } else if (x >= 100 && x < 120 && y >= 40 && y < 60) {
                level = 8; // the block
            } else if ((x == 11 || x == 21) && y >= 13 && y <= 19) {
                level = 15; // the cursor's sides
            }
            unsigned v = (unsigned)(level * 17);
            row[x] = 0xff000000u | v << 16 | v << 8 | v;
        }
    }
}

static void draw(const char *dir, const char *name, int w, int h, bool screen_only, look_t look, const panel_t *p,
                 const uint8_t *frame, const char *message) {
    cairo_surface_t *picture = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(picture);
    layout_t l = layout_fit(w, h, screen_only);
    l.devices = p->grid_open; // the "used" panel as a debug build has it
    paint_window(cr, &l, look);
    paint_column(cr, &l, look, p);
    paint_screen(cr, &l, look, frame, message);
    expect(cairo_status(cr) == CAIRO_STATUS_SUCCESS, "%s: cairo %s", name, cairo_status_to_string(cairo_status(cr)));
    // the screen's pixels are where the layout says: the block at 100,40 is lit in its middle
    cairo_surface_flush(picture);
    const uint8_t *data = cairo_image_surface_get_data(picture);
    int stride = cairo_image_surface_get_stride(picture);
    int px = l.sx + 110 * l.pixel + l.pixel / 2, py = l.sy + 50 * l.pixel + l.pixel / 2;
    uint32_t v = *(const uint32_t *)(data + py * stride + px * 4);
    int brightest = (int)((v >> 16) & 0xff) > (int)((v >> 8) & 0xff) ? (int)((v >> 16) & 0xff) : (int)((v >> 8) & 0xff);
    expect(brightest > 60, "%s: the screen's block is not lit (%08x)", name, v);
    v = *(const uint32_t *)(data + (l.sy + 2) * stride + (l.sx + 127 * l.pixel) * 4);
    brightest = (int)((v >> 16) & 0xff) > (int)((v >> 8) & 0xff) ? (int)((v >> 16) & 0xff) : (int)((v >> 8) & 0xff);
    expect(brightest < 60, "%s: an unlit pixel is lit (%08x)", name, v);
    if (dir != NULL) {
        char path[512];
        snprintf(path, sizeof path, "%s/%s.png", dir, name);
        expect(cairo_surface_write_to_png(picture, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    }
    cairo_destroy(cr);
    cairo_surface_destroy(picture);
}

static void drawing(const char *dir) {
    static uint8_t frame[64 * 512];
    fake_frame(frame);
    // the meter: not known yet; quiet; under the mouse; high (DSP over METER_HIGH, a dropout
    // just now)
    panel_t idle = {.out_level = 0.8, .input = INPUT_OFF, .dsp = -1};
    panel_t used = {
        .dsp = 23,
        .drops = 0,
        .key_down = {false, true, false},
        .knob_turns = {0, 3, -5},
        .hover = CONTROL_GRID,
        .grid_open = true,
        .plugin_open = true,
        .input = INPUT_SYS,
        .out_level = 0.6,
    };
    panel_t muted = {.hover = CONTROL_COLOR, .input = INPUT_MIC, .out_level = 0.6, .muted = true,
                     .dsp = 87, .drops = 12, .dsp_high = true, .drop_fresh = true};
    panel_t meter_hover = {.hover = CONTROL_METER, .out_level = 0.8, .dsp = 41, .drops = 1234};
    for (int c = 0; c < COLORS; c++) {
        char name[40], message[40];
        look_t look = {c};
        snprintf(name, sizeof name, "%s", look_color_name(c));
        snprintf(message, sizeof message, "color: %s", look_color_name(c));
        draw(dir, name, 1000, 440, false, look, c == 1 ? &used : &idle, frame, c == 2 ? message : NULL);
        snprintf(name, sizeof name, "%s_big", look_color_name(c));
        draw(dir, name, 2000, 880, false, look, &muted, frame, NULL);
    }
    draw(dir, "white_small", 333, 146, false, look_default(), &muted, frame, NULL);
    draw(dir, "white_meter_hover", 1000, 440, false, look_default(), &meter_hover, frame, NULL);
    draw(dir, "orange_screen", 1920, 1080, true, (look_t){COLOR_ORANGE}, &idle, frame, "color: orange");
}

int main(int argc, char **argv) {
    layout_sizes();
    looks();
    drawing(argc > 1 ? argv[1] : NULL);
    printf(fails ? "window: %d failed\n" : "window: ok\n", fails);
    return fails != 0;
}
