/*
 * device_skin_test.c: hit testing and png renders for platform/linux/device_skin.c
 *
 * cc -std=c11 -Wall -Wextra -I matron/src/platform/linux $(pkg-config --cflags --libs cairo) \
 *    linux/tests/device_skin_test.c matron/src/platform/linux/device_skin.c \
 *    matron/src/platform/linux/vgrid_skin.c matron/src/platform/linux/varc_skin.c \
 *    matron/src/platform/linux/vkeys_skin.c matron/src/platform/linux/vcrow_skin.c \
 *    matron/src/platform/linux/skin_theme.c \
 *    -lm -o /tmp/dst && /tmp/dst [out_dir]
 *
 * (-std=gnu11 where c11 hides M_PI.) with out_dir it also writes skin_<w>x<h>.png renders,
 * in the NORNS look and in TERM with each palette (skin_..._term_<palette>.png), and the grid,
 * arc, keyboard and crow windows, to look at.
 */

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "device_skin.h"
#include "varc_skin.h"
#include "vcrow_skin.h"
#include "vgrid_skin.h"
#include "vkeys_skin.h"

static int failures = 0;

#define CHECK(cond, ...)                                                                                               \
    do {                                                                                                               \
        if (!(cond)) {                                                                                                 \
            failures++;                                                                                                \
            printf("FAIL %s:%d: ", __FILE__, __LINE__);                                                                \
            printf(__VA_ARGS__);                                                                                       \
            printf("\n");                                                                                              \
        }                                                                                                              \
    } while (0)

// layout units -> device pixels
static double px(const skin_geom_t *g, double u) {
    return g->ox + u * g->s;
}
static double py(const skin_geom_t *g, double u) {
    return g->oy + u * g->s;
}

static void test_geom(int w, int h) {
    skin_geom_t g;
    skin_geom(w, h, &g);
    // the layout fits, centred
    CHECK(g.ox >= -0.01 && g.oy >= -0.01, "%dx%d: origin %.1f,%.1f", w, h, g.ox, g.oy);
    CHECK(g.ox + SKIN_W * g.s <= w + 0.01 && g.oy + SKIN_H * g.s <= h + 0.01, "%dx%d: layout overflows", w, h);
    CHECK(fabs(g.ox - (w - SKIN_W * g.s - g.ox)) < 1 && fabs(g.oy - (h - SKIN_H * g.s - g.oy)) < 1,
          "%dx%d: not centred", w, h);
    // the oled: whole device pixels, inside the screen's area (20,20 800x400), centred in it
    CHECK(g.oled_px >= 1, "%dx%d: oled px %d", w, h, g.oled_px);
    CHECK(g.oled_x >= px(&g, 20) - 0.5 && g.oled_x + 128 * g.oled_px <= px(&g, 820) + 0.5,
          "%dx%d: oled x outside the screen's area", w, h);
    CHECK(g.oled_y >= py(&g, 20) - 0.5 && g.oled_y + 64 * g.oled_px <= py(&g, 420) + 0.5,
          "%dx%d: oled y outside the screen's area", w, h);
    CHECK(fabs((g.oled_x + 64 * g.oled_px) - px(&g, 420)) <= 1, "%dx%d: oled not centred", w, h);
    // as large as whole pixels allow: one more would not fit
    CHECK((g.oled_px + 1) * 128 > 800 * g.s || (g.oled_px + 1) * 64 > 400 * g.s, "%dx%d: oled could be larger",
          w, h);

    // K1-K3 and E1-E3 in the column, one row each
    static const double k[3][2] = {{872, 50}, {872, 110}, {872, 170}};
    static const double e[3][2] = {{944, 50}, {944, 110}, {944, 170}};
    for (int i = 0; i < 3; i++) {
        int hk = skin_hit(&g, px(&g, k[i][0]), py(&g, k[i][1]));
        CHECK(hk == SKIN_K1 + i, "%dx%d: K%d centre hits %d", w, h, i + 1, hk);
        int he = skin_hit(&g, px(&g, e[i][0]), py(&g, e[i][1]));
        CHECK(he == SKIN_E1 + i, "%dx%d: E%d centre hits %d", w, h, i + 1, he);
        // the knob's rim still turns it
        he = skin_hit(&g, px(&g, e[i][0] + 20), py(&g, e[i][1]));
        CHECK(he == SKIN_E1 + i, "%dx%d: E%d rim hits %d", w, h, i + 1, he);
        // the wheel in the column: the nearest knob
        CHECK(skin_nearest_enc(&g, px(&g, e[i][0] - 30), py(&g, e[i][1] + 4)) == i + 1, "%dx%d: nearest E%d", w, h,
              i + 1);
        // between a key and its knob: nothing
        CHECK(skin_hit(&g, px(&g, 905), py(&g, k[i][1] + 26)) == SKIN_NONE, "%dx%d: row %d gap", w, h, i + 1);
    }
    // the wheel over the screen: E1 / E2 / E3 by its thirds
    CHECK(skin_nearest_enc(&g, px(&g, 100), py(&g, 200)) == 1, "%dx%d: screen left is not E1", w, h);
    CHECK(skin_nearest_enc(&g, px(&g, 420), py(&g, 200)) == 2, "%dx%d: screen middle is not E2", w, h);
    CHECK(skin_nearest_enc(&g, px(&g, 760), py(&g, 200)) == 3, "%dx%d: screen right is not E3", w, h);

    // the toggles: two columns, text only (MIC and PLUGIN, the plugin's window, in the last row)
    static const struct {
        int id;
        double x, y;
    } t[] = {{SKIN_GRID, 846, 232}, {SKIN_ARC, 914, 232}, {SKIN_KEYS, 846, 260},
             {SKIN_CROW, 914, 260}, {SKIN_MIC, 846, 288}, {SKIN_PLUG, 914, 288}};
    for (unsigned i = 0; i < sizeof t / sizeof t[0]; i++) {
        int ht = skin_hit(&g, px(&g, t[i].x + 30), py(&g, t[i].y + 11));
        CHECK(ht == t[i].id, "%dx%d: toggle %u hits %d, want %d", w, h, i, ht, t[i].id);
    }
    // no menu page buttons any more (K1 opens the menu): nothing above the keys
    CHECK(skin_hit(&g, px(&g, 910), py(&g, 10)) == SKIN_NONE, "%dx%d: something above K1/E1", w, h);

    // the OUT level: horizontal, 884 = 0 .. 972 = 1; MUTE under it
    CHECK(skin_hit(&g, px(&g, 928), py(&g, 352)) == SKIN_FADER, "%dx%d: level middle", w, h);
    CHECK(skin_hit(&g, px(&g, 880), py(&g, 352)) == SKIN_FADER && skin_hit(&g, px(&g, 976), py(&g, 352)) == SKIN_FADER,
          "%dx%d: level ends (the cap sticks out)", w, h);
    CHECK(skin_hit(&g, px(&g, 910), py(&g, 383)) == SKIN_MUTE, "%dx%d: mute", w, h);
    // the look switch under MUTE: NORNS left, TERM right, in either look
    for (int term = 0; term <= 1; term++) {
        skin_look_t l = skin_look_default();
        l.term = term;
        skin_set_look(&l);
        CHECK(skin_hit(&g, px(&g, 877), py(&g, 409)) == SKIN_LOOK_NORNS, "%dx%d: NORNS (term %d)", w, h, term);
        CHECK(skin_hit(&g, px(&g, 943), py(&g, 409)) == SKIN_LOOK_TERM, "%dx%d: TERM (term %d)", w, h, term);
        CHECK(skin_hit(&g, px(&g, 910), py(&g, 396)) != SKIN_LOOK_NORNS, "%dx%d: switch reaches MUTE", w, h);
        CHECK(skin_hit(&g, px(&g, 910), py(&g, 430)) == SKIN_NONE, "%dx%d: something under the switch", w, h);
    }
    skin_look_t norns = skin_look_default();
    skin_set_look(&norns);
    CHECK(fabs(skin_fader_value(&g, px(&g, 884), 0)) < 1e-6 && fabs(skin_fader_value(&g, px(&g, 972), 0) - 1) < 1e-6,
          "%dx%d: level left 0, right 1", w, h);
    CHECK(fabs(skin_fader_value(&g, px(&g, 928), 0) - 0.5) < 1e-6, "%dx%d: level middle 0.5", w, h);
    CHECK(skin_fader_value(&g, px(&g, 700), 0) == 0 && skin_fader_value(&g, px(&g, 1100), 0) == 1,
          "%dx%d: level clamps", w, h);

    // the screen takes no clicks as a control (the oled has the mouse for the MIX page)
    CHECK(skin_hit(&g, px(&g, 420), py(&g, 220)) == SKIN_NONE, "%dx%d: screen hits a control", w, h);
    CHECK(skin_hit(&g, 1, 1) == SKIN_NONE, "%dx%d: corner hits a control", w, h);
    // oled pixels under the mouse
    int ox = -1, oy = -1;
    CHECK(skin_oled_pixel(&g, g.oled_x + 0.5, g.oled_y + 0.5, &ox, &oy) && ox == 0 && oy == 0, "%dx%d: oled 0,0", w, h);
    CHECK(skin_oled_pixel(&g, g.oled_x + 127.5 * g.oled_px, g.oled_y + 63.5 * g.oled_px, &ox, &oy) && ox == 127 &&
              oy == 63,
          "%dx%d: oled 127,63 (%d,%d)", w, h, ox, oy);
    CHECK(!skin_oled_pixel(&g, g.oled_x - 1, g.oled_y + 5, &ox, &oy) &&
              !skin_oled_pixel(&g, g.oled_x + 5, g.oled_y + 64 * g.oled_px, &ox, &oy),
          "%dx%d: off the oled", w, h);
}

// screen only: the oled as large as whole pixels allow, centred, nothing to hit
static void test_screen_only(int w, int h) {
    skin_geom_t g;
    skin_geom_screen(w, h, &g);
    int want = (w / 128 < h / 64 ? w / 128 : h / 64);
    want = want < 1 ? 1 : want;
    CHECK(g.screen_only, "%dx%d: screen only not set", w, h);
    CHECK(g.oled_px == want, "%dx%d: oled px %d, want %d", w, h, g.oled_px, want);
    CHECK(g.oled_x >= 0 && g.oled_x + 128 * g.oled_px <= w, "%dx%d: oled x overflows", w, h);
    CHECK(g.oled_y >= 0 && g.oled_y + 64 * g.oled_px <= h, "%dx%d: oled y overflows", w, h);
    CHECK(abs(g.oled_x - (w - g.oled_x - 128 * g.oled_px)) <= 1, "%dx%d: oled not centred", w, h);
    // where K1 and E3 sit in the column there is nothing now
    skin_geom_t win;
    skin_geom(w, h, &win);
    CHECK(skin_hit(&g, px(&win, 872), py(&win, 50)) == SKIN_NONE, "%dx%d: K1 still hit", w, h);
    CHECK(skin_hit(&g, px(&win, 944), py(&win, 170)) == SKIN_NONE, "%dx%d: E3 still hit", w, h);
    // the wheel by thirds
    CHECK(skin_nearest_enc(&g, 1, h / 2.0) == 1, "%dx%d: left third is not E1", w, h);
    CHECK(skin_nearest_enc(&g, w / 2.0, h / 2.0) == 2, "%dx%d: middle third is not E2", w, h);
    CHECK(skin_nearest_enc(&g, w - 1, h / 2.0) == 3, "%dx%d: right third is not E3", w, h);
    // the oled still takes the mouse: its corners are its corner pixels
    int ox, oy;
    CHECK(skin_oled_pixel(&g, g.oled_x + 0.5, g.oled_y + 0.5, &ox, &oy) && ox == 0 && oy == 0,
          "%dx%d: top left oled pixel", w, h);
    CHECK(skin_oled_pixel(&g, g.oled_x + 128 * g.oled_px - 0.5, g.oled_y + 64 * g.oled_px - 0.5, &ox, &oy) &&
              ox == 127 && oy == 63,
          "%dx%d: bottom right oled pixel", w, h);
}

// a fake menu frame, like the HOME page
static cairo_surface_t *fake_oled(void) {
    cairo_surface_t *s = cairo_image_surface_create(CAIRO_FORMAT_RGB24, 128, 64);
    cairo_t *cr = cairo_create(s);
    cairo_set_source_rgb(cr, 0, 0, 0);
    cairo_paint(cr);
    cairo_set_antialias(cr, CAIRO_ANTIALIAS_NONE);
    const char *lines[] = {"HOME", "", "SELECT >", "SYSTEM >", "SLEEP >"};
    for (int i = 0; i < 5; i++) {
        double l = i == 2 ? 1 : 0.3;
        cairo_set_source_rgb(cr, l, l, l);
        cairo_move_to(cr, 0, 10 * (i + 1));
        cairo_set_font_size(cr, 8);
        cairo_show_text(cr, lines[i]);
    }
    cairo_destroy(cr);
    return s;
}

static void render(const char *dir, int w, int h, const skin_state_t *st, const char *tag) {
    skin_geom_t g;
    if (strstr(tag, "_screen") != NULL) {
        skin_geom_screen(w, h, &g);
    } else {
        skin_geom(w, h, &g);
    }
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(out);
    cairo_surface_t *oled = fake_oled();
    // as sdl_bridge.cc draws it: the screen, then the controls (a message goes over the screen)
    skin_draw_static(cr, &g);
    skin_draw_oled(cr, &g, oled);
    skin_draw_controls(cr, &g, st);
    char path[512];
    snprintf(path, sizeof path, "%s/skin_%dx%d%s.png", dir, w, h, tag);
    CHECK(cairo_surface_write_to_png(out, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    cairo_surface_destroy(oled);
    cairo_destroy(cr);
    cairo_surface_destroy(out);
}

static void test_vgrid(const char *dir, int size) {
    int cols = vgrid_sizes[size][0], rows = vgrid_sizes[size][1], uw, uh, c, r;
    vgrid_skin_units(cols, rows, &uw, &uh);
    int w = uw * 2, h = uh * 2;
    vgrid_geom_t g;
    vgrid_skin_geom(w, h, cols, rows, &g);
    // key centres (pitch 44, key 31, 18 + 26.5 to the first key) hit their key
    for (int y = 0; y < rows; y++) {
        for (int x = 0; x < cols; x++) {
            double px = g.ox + (44.5 + x * 44 + 15.5) * g.s, py = g.oy + (44.5 + y * 44 + 15.5) * g.s;
            CHECK(vgrid_skin_hit(&g, px, py, &c, &r) && c == x && r == y, "%dx%d: key %d,%d hits %d,%d", cols, rows,
                  x, y, c, r);
        }
    }
    CHECK(!vgrid_skin_hit(&g, 2, 2, &c, &r), "%dx%d: corner hits a key", cols, rows);
    CHECK(!vgrid_skin_hit(&g, w - 2, h / 2.0, &c, &r), "%dx%d: right edge hits a key", cols, rows);
    // the size switch sits under the plate, in the middle, and no key is under it
    int found[4] = {0};
    for (double x = 0; x < w; x += 2) {
        int s = vgrid_skin_hit_size(&g, x, g.oy + (uh - 50 + 4 + 13 + 5) * g.s);
        found[s] = 1;
    }
    CHECK(found[1] && found[2] && found[3], "%dx%d: size switch has 64 128 256", cols, rows);
    CHECK(vgrid_skin_hit_size(&g, w / 2.0, g.oy + 60 * g.s) == 0, "%dx%d: switch on the keys", cols, rows);
    if (dir == NULL) {
        return;
    }
    uint8_t level[VGRID_MAX][VGRID_MAX] = {{0}}, held[VGRID_MAX][VGRID_MAX] = {{0}};
    for (int x = 0; x < cols; x++) {
        level[x % rows][x] = 15;
        level[rows - 1][x] = (uint8_t)(x * 15 / (cols - 1));
    }
    level[3][5] = 4;
    held[2][6] = VGRID_HELD_MOUSE;
    held[5][7] = VGRID_HELD_LATCH;
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(out);
    vgrid_skin_draw(cr, &g, w, h, level, 15, held, size);
    char path[512];
    snprintf(path, sizeof path, "%s/vgrid_%d.png", dir, cols * rows);
    CHECK(cairo_surface_write_to_png(out, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    cairo_destroy(cr);
    cairo_surface_destroy(out);
}

static void test_varc(const char *dir) {
    int uw, uh;
    varc_skin_units(4, &uw, &uh);
    int w = uw * 2, h = uh * 2;
    varc_geom_t g;
    varc_skin_geom(w, h, 4, &g);
    for (int n = 0; n < 4; n++) {
        double cx, cy;
        varc_skin_center(&g, n, &cx, &cy);
        CHECK(varc_skin_hit(&g, cx, cy) == n, "arc: centre of ring %d", n);
        CHECK(varc_skin_hit(&g, cx + 80 * g.s, cy) == n, "arc: rim of ring %d", n);
        CHECK(cx > 0 && cx < w && cy > 0 && cy < h, "arc: ring %d inside", n);
    }
    CHECK(varc_skin_hit(&g, 2, 2) == -1, "arc: corner hits a ring");
    if (dir == NULL) {
        return;
    }
    uint8_t ring[VARC_RINGS][VARC_LEDS] = {{0}};
    for (int x = 0; x < 64; x++) {
        ring[0][x] = x < 24 ? 15 : 0;
        ring[1][x] = (uint8_t)(x / 4);
        ring[3][x] = x >= 40 ? 6 : 0;
    }
    ring[2][10] = 15;
    double angle[4] = {0, 0.1, 0.2, 0.3};
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(out);
    varc_skin_draw(cr, &g, w, h, ring, 15, angle, 2);
    char path[512];
    snprintf(path, sizeof path, "%s/varc.png", dir);
    CHECK(cairo_surface_write_to_png(out, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    cairo_destroy(cr);
    cairo_surface_destroy(out);
}

static void test_vkeys(const char *dir) {
    int uw, uh, key = -1, vel = 0;
    vkeys_skin_units(&uw, &uh);
    int w = uw * 2, h = uh * 2;
    vkeys_geom_t g;
    vkeys_skin_geom(w, h, &g);
    // layout units: keys start at 32,86; white keys 44 x 190, black 27 x 118
    double kx = g.ox + 32 * g.s, ky = g.oy + 86 * g.s;
    // the front of each white key: C D E F G A B C ...
    static const int whites[15] = {0, 2, 4, 5, 7, 9, 11, 12, 14, 16, 17, 19, 21, 23, 24};
    for (int i = 0; i < 15; i++) {
        int c = vkeys_skin_hit(&g, kx + (i * 44 + 22) * g.s, ky + 170 * g.s, &key, &vel);
        CHECK(c == VK_KEY && key == whites[i], "keys: white %d hits %d (key %d)", i, c, key);
        CHECK(vel > 100, "keys: front of a key is loud (%d)", vel);
    }
    // black keys over the white ones: C# between C and D, at the top
    int c = vkeys_skin_hit(&g, kx + 44 * g.s, ky + 20 * g.s, &key, &vel);
    CHECK(c == VK_KEY && key == 1, "keys: C# hits %d (key %d)", c, key);
    CHECK(vel < 60, "keys: back of a key is soft (%d)", vel);
    c = vkeys_skin_hit(&g, kx + (7 * 44 + 4 * 44) * g.s, ky + 60 * g.s, &key, &vel);
    CHECK(c == VK_KEY && key == 18, "keys: upper F# hits %d (key %d)", c, key);
    // E and F have no black key between them
    c = vkeys_skin_hit(&g, kx + 3 * 44 * g.s, ky + 40 * g.s, &key, &vel);
    CHECK(c == VK_KEY && (key == 4 || key == 5), "keys: between E and F hits %d (key %d)", c, key);
    // the strip
    int found[VK_KEY + 1] = {0};
    for (double x = 0; x < w; x += 2) {
        int hit = vkeys_skin_hit(&g, x, g.oy + (32 + 17) * g.s, &key, &vel);
        found[hit] = 1;
    }
    CHECK(found[VK_OCT_DOWN] && found[VK_OCT_UP] && found[VK_VEL_DOWN] && found[VK_VEL_UP] && found[VK_LATCH],
          "keys: strip has octave, velocity and latch");
    CHECK(!found[VK_KEY], "keys: strip hits a key");
    CHECK(vkeys_skin_hit(&g, 2, 2, &key, &vel) == VK_NONE, "keys: corner");

    // notes and the computer keyboard
    vkeys_state_t st;
    memset(&st, 0, sizeof st);
    st.octave = 3;
    CHECK(vkeys_note(&st, 0) == 48 && vkeys_note(&st, 12) == 60, "keys: octave 3 is C3 (48), middle C 60");
    int ctl;
    CHECK(vkeys_typed(4, &ctl) == 0 && ctl == VK_NONE, "keys: A plays C");
    CHECK(vkeys_typed(26, &ctl) == 1, "keys: W plays C#");
    CHECK(vkeys_typed(14, &ctl) == 12, "keys: K plays the upper C");
    CHECK(vkeys_typed(52, &ctl) == 17, "keys: ' plays the upper F");
    CHECK(vkeys_typed(29, &ctl) == -1 && ctl == VK_OCT_DOWN, "keys: Z is octave down");
    CHECK(vkeys_typed(27, &ctl) == -1 && ctl == VK_OCT_UP, "keys: X is octave up");
    CHECK(vkeys_typed(6, &ctl) == -1 && ctl == VK_VEL_DOWN, "keys: C is velocity down");
    CHECK(vkeys_typed(25, &ctl) == -1 && ctl == VK_VEL_UP, "keys: V is velocity up");
    CHECK(vkeys_typed(20, &ctl) == -1 && ctl == VK_NONE, "keys: Q plays nothing");
    for (int k = 0; k < 18; k++) {
        CHECK(vkeys_typed(vkeys_typed_usage(k), &ctl) == k, "keys: usage round trip %d", k);
    }
    CHECK(vkeys_typed_usage(20) == -1, "keys: no computer key above F");
    if (dir == NULL) {
        return;
    }
    st.velocity = 100;
    st.latch = 1;
    st.held[0] = VKEYS_HELD_MOUSE;
    st.held[4] = VKEYS_HELD_LATCH;
    st.held[13] = VKEYS_HELD_TYPED;
    static const char *labels[18] = {"A", "W", "S", "E", "D", "F", "T", "G", "Y", "H", "U", "J", "K", "O", "L", "P", ";", "'"};
    for (int k = 0; k < 18; k++) {
        st.typed_label[k] = labels[k];
    }
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    cairo_t *cr = cairo_create(out);
    vkeys_skin_draw(cr, &g, w, h, &st);
    char path[512];
    snprintf(path, sizeof path, "%s/vkeys.png", dir);
    CHECK(cairo_surface_write_to_png(out, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
    cairo_destroy(cr);
    cairo_surface_destroy(out);
}

static void test_vcrow(const char *dir) {
    int uw, uh;
    vcrow_skin_units(&uw, &uh);
    CHECK(uw > 800 && uw < 900 && uh > 300 && uh < 360, "crow: %dx%d units", uw, uh);
    int w = uw * 2, h = uh * 2;
    vcrow_geom_t g;
    vcrow_skin_geom(w, h, &g);
    // layout units: input columns centred at 104 and 228, outputs from 380, knobs at y 146
#define CX(u) (g.ox + (u) * g.s)
#define CY(u) (g.oy + (u) * g.s)
    CHECK(vcrow_skin_hit(&g, CX(104), CY(146)) == 0, "crow: input 1 knob");
    CHECK(vcrow_skin_hit(&g, CX(228), CY(146)) == 1, "crow: input 2 knob");
    CHECK(vcrow_skin_hit(&g, CX(228), CY(290)) == 1, "crow: input 2 scope");
    CHECK(vcrow_skin_hit(&g, CX(380), CY(146)) == -1, "crow: output 1 is no input");
    CHECK(vcrow_skin_hit(&g, CX(104), CY(20)) == -1, "crow: above the labels");
    CHECK(vcrow_skin_hit(&g, 1, 1) == -1, "crow: corner");
#undef CX
#undef CY
    if (dir == NULL) {
        return;
    }
    static vcrow_view_t v;
    memset(&v, 0, sizeof v);
    v.in[0] = 2.5;
    v.in[1] = -3;
    v.out[0] = 3.5;
    v.out[1] = -2;
    v.out[2] = 0;
    v.out[3] = 10;
    snprintf(v.mode[0], VCROW_LABEL, "stream 0.1s");
    snprintf(v.mode[1], VCROW_LABEL, "change 1V rising");
    for (int k = 0; k < VCROW_SCOPE; k++) {
        double t = k * VCROW_SCOPE_BIN;
        float lfo = (float)(5 * sin(2 * M_PI * t));
        float fast_lo = -1.5f, fast_hi = 1.5f; // an oscillator far above the bin rate
        v.scope_min[0][k] = v.scope_max[0][k] = k < 80 ? 0.0f : 2.5f;
        v.scope_min[1][k] = v.scope_max[1][k] = -3;
        v.scope_min[2][k] = v.scope_max[2][k] = lfo;
        v.scope_min[3][k] = fast_lo;
        v.scope_max[3][k] = fast_hi;
        v.scope_min[4][k] = v.scope_max[4][k] = (k / 20) % 2 ? 5.0f : 0.0f;
        v.scope_min[5][k] = v.scope_max[5][k] = 10;
    }
    for (int held = 0; held <= 1; held++) {
        cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
        cairo_t *cr = cairo_create(out);
        vcrow_skin_draw(cr, &g, w, h, &v, held ? 2 : 0);
        char path[512];
        snprintf(path, sizeof path, "%s/vcrow%s.png", dir, held ? "_held" : "");
        CHECK(cairo_surface_write_to_png(out, path) == CAIRO_STATUS_SUCCESS, "write %s", path);
        cairo_destroy(cr);
        cairo_surface_destroy(out);
    }
}

// the look: its text form (~/.look) and back, and what a damaged file gives
static void test_look_text(void) {
    skin_look_t d = skin_look_default();
    CHECK(!d.term && d.palette == SKIN_PALETTE_GREEN && d.glow, "default: NORNS, green, glow");
    char buf[128];
    for (int term = 0; term <= 1; term++) {
        for (int p = 0; p < SKIN_PALETTES; p++) {
            for (int glow = 0; glow <= 1; glow++) {
                skin_look_t l = {term, p, glow};
                skin_look_format(&l, buf, sizeof buf);
                skin_look_t r = skin_look_parse(buf);
                CHECK(r.term == l.term && r.palette == l.palette && r.glow == l.glow, "round trip: %s", buf);
            }
        }
    }
    skin_look_t r = skin_look_parse("look term palette amber");
    CHECK(r.term && r.palette == SKIN_PALETTE_AMBER && r.glow, "missing keys keep the default");
    r = skin_look_parse("look plaid palette purple glow 7 junk");
    CHECK(!r.term && r.palette == SKIN_PALETTE_GREEN && r.glow, "bad values keep the default");
    // a file from before (it had scanlines): what is still known is kept
    r = skin_look_parse("look term palette modern glow 0 scanlines 1\n");
    CHECK(r.term && r.palette == SKIN_PALETTE_MODERN && !r.glow, "an older file");
    r = skin_look_parse("");
    CHECK(!r.term && r.palette == SKIN_PALETTE_GREEN, "empty file: the default");
    r = skin_look_parse(NULL);
    CHECK(!r.term, "no file: the default");
    CHECK(skin_palette_by_name("amber") == SKIN_PALETTE_AMBER && skin_palette_by_name("modern") == SKIN_PALETTE_MODERN &&
              skin_palette_by_name("blue") == -1 && skin_palette_by_name(NULL) == -1,
          "palette names");
    // out of range: clamped
    skin_look_t bad = {5, 9, 3};
    skin_set_look(&bad);
    skin_look_t got = skin_get_look();
    CHECK(got.term == 1 && got.palette == SKIN_PALETTE_GREEN && got.glow == 1, "set clamps");
    skin_set_look(&d);
}

static uint32_t pixel(cairo_surface_t *s, int x, int y) {
    cairo_surface_flush(s);
    return ((uint32_t *)(cairo_image_surface_get_data(s) + y * cairo_image_surface_get_stride(s)))[x] & 0xffffff;
}

// TERM: the oled drawn again over itself gives the same pixels (the window redraws the screen
// alone for each frame: nothing may build up), glow shows next to a lit pixel only with glow
// on, and the static layer is in the palette's colours
static void test_term_draw(void) {
    skin_geom_t g;
    skin_geom(1000, 440, &g);
    cairo_surface_t *oled = cairo_image_surface_create(CAIRO_FORMAT_RGB24, 128, 64);
    cairo_t *o = cairo_create(oled);
    cairo_set_source_rgb(o, 0, 0, 0);
    cairo_paint(o);
    cairo_set_source_rgb(o, 1, 1, 1);
    cairo_rectangle(o, 60, 30, 4, 4); // a lit block in the middle
    cairo_fill(o);
    cairo_destroy(o);
    // the oled pixel just left of the block, two pixels off: dark, unless it glows
    int gx = g.oled_x + 58 * g.oled_px + g.oled_px / 2, gy = g.oled_y + 31 * g.oled_px + g.oled_px / 2;
    int lx = g.oled_x + 61 * g.oled_px + g.oled_px / 2; // inside the block
    for (int p = 0; p < SKIN_PALETTES; p++) {
        uint32_t near[2] = {0, 0};
        for (int glow = 0; glow <= 1; glow++) {
            skin_look_t l = {1, p, glow};
            skin_set_look(&l);
            cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_RGB24, 1000, 440);
            cairo_t *cr = cairo_create(out);
            skin_draw_static(cr, &g);
            skin_draw_oled(cr, &g, oled);
            cairo_surface_flush(out);
            size_t n = (size_t)cairo_image_surface_get_stride(out) * 440;
            unsigned char *once = malloc(n);
            memcpy(once, cairo_image_surface_get_data(out), n);
            for (int i = 0; i < 5; i++) {
                skin_draw_oled(cr, &g, oled);
            }
            cairo_surface_flush(out);
            CHECK(memcmp(once, cairo_image_surface_get_data(out), n) == 0,
                  "TERM %d glow %d: the oled drawn again changes the picture", p, glow);
            free(once);
            near[glow] = pixel(out, gx, gy);
            uint32_t lit = pixel(out, lx, gy);
            CHECK(((lit >> 8) & 0xff) > 0x80, "TERM %d: a lit pixel is bright (%06x)", p, lit);
            // the window's background in the palette, not the norns grey
            CHECK(pixel(out, 2, 2) != 0x111214, "TERM %d: the background is the norns look's", p);
            cairo_destroy(cr);
            cairo_surface_destroy(out);
        }
        int dark = (near[0] >> 8) & 0xff, glowing = (near[1] >> 8) & 0xff;
        CHECK(glowing > dark + 8, "TERM %d: no glow next to a lit pixel (%06x vs %06x)", p, near[1], near[0]);
    }
    skin_look_t d = skin_look_default();
    skin_set_look(&d);
    cairo_surface_destroy(oled);
}

// a frame with a block at x,y (oled pixels), level v (0-15)
static cairo_surface_t *block_oled(int x, int y, int v) {
    cairo_surface_t *s = cairo_image_surface_create(CAIRO_FORMAT_RGB24, 128, 64);
    cairo_t *o = cairo_create(s);
    cairo_set_source_rgb(o, 0, 0, 0);
    cairo_paint(o);
    cairo_set_source_rgb(o, 0.3, 0.3, 0.3);
    cairo_rectangle(o, 0, 0, 128, 3); // a line along the top, unchanged
    cairo_fill(o);
    cairo_set_source_rgb(o, v / 15.0, v / 15.0, v / 15.0);
    cairo_rectangle(o, x, y, 5, 3);
    cairo_fill(o);
    cairo_destroy(o);
    return s;
}

// the window draws only the part of the screen that changed (skin_oled_damage): it must give
// the same picture as drawing all of it, in every look, windowed and screen only
static void test_partial(int w, int h, int only) {
    skin_geom_t g;
    if (only) {
        skin_geom_screen(w, h, &g);
    } else {
        skin_geom(w, h, &g);
    }
    skin_look_t looks[] = {{0, 0, 1}, {1, 0, 1}, {1, 1, 0}, {1, 2, 0}, {1, 2, 1}};
    for (unsigned k = 0; k < sizeof looks / sizeof looks[0]; k++) {
        skin_set_look(&looks[k]);
        cairo_surface_t *a = block_oled(40, 30, 15), *b = block_oled(44, 33, 9);
        cairo_surface_t *part = cairo_image_surface_create(CAIRO_FORMAT_RGB24, w, h);
        cairo_surface_t *whole = cairo_image_surface_create(CAIRO_FORMAT_RGB24, w, h);
        // frame a, all of it; then b where it differs from a
        cairo_t *cr = cairo_create(part);
        skin_draw_static(cr, &g);
        skin_draw_oled(cr, &g, a);
        int x, y, dw, dh;
        skin_oled_damage(&g, 40, 30, 48, 35, &x, &y, &dw, &dh);
        CHECK(x >= 0 && y >= 0 && x + dw <= w && y + dh <= h, "%dx%d: damage outside the canvas", w, h);
        CHECK(x <= g.oled_x + 40 * g.oled_px && x + dw >= g.oled_x + 49 * g.oled_px, "%dx%d: damage misses", w, h);
        cairo_rectangle(cr, x, y, dw, dh);
        cairo_clip(cr);
        skin_draw_oled(cr, &g, b);
        cairo_destroy(cr);
        // frame b from scratch (another palette first: the glow is worked out anew)
        skin_look_t other = looks[k];
        other.palette = (other.palette + 1) % SKIN_PALETTES;
        skin_set_look(&other);
        cr = cairo_create(whole);
        skin_draw_oled(cr, &g, b);
        skin_set_look(&looks[k]);
        skin_draw_static(cr, &g);
        skin_draw_oled(cr, &g, b);
        cairo_destroy(cr);
        cairo_surface_flush(part);
        cairo_surface_flush(whole);
        // the same, but for cairo's smoothing of the glow, which rounds by where it starts:
        // one level at most
        int diff = 0, most = 0;
        for (int yy = 0; yy < h; yy++) {
            for (int xx = 0; xx < w; xx++) {
                uint32_t p1 = pixel(part, xx, yy), p2 = pixel(whole, xx, yy);
                for (int c = 0; c < 24; c += 8) {
                    int d = abs((int)((p1 >> c) & 0xff) - (int)((p2 >> c) & 0xff));
                    most = d > most ? d : most;
                }
                diff += p1 != p2;
            }
        }
        int glows = looks[k].term && looks[k].glow;
        CHECK(glows ? most <= 1 : diff == 0, "%dx%d%s look %u: the part drawn again differs in %d pixels, by up to %d",
              w, h, only ? " screen" : "", k, diff, most);
        cairo_surface_destroy(a);
        cairo_surface_destroy(b);
        cairo_surface_destroy(part);
        cairo_surface_destroy(whole);
    }
    skin_look_t d = skin_look_default();
    skin_set_look(&d);
}

int main(int argc, char **argv) {
    test_varc(argc > 1 ? argv[1] : NULL);
    test_vkeys(argc > 1 ? argv[1] : NULL);
    test_vcrow(argc > 1 ? argv[1] : NULL);
    for (int size = 1; size <= 3; size++) {
        test_vgrid(argc > 1 ? argv[1] : NULL, size);
    }
    int sizes[][2] = {{1000, 440}, {2000, 880}, {1600, 900}, {500, 220}, {2400, 900}, {700, 1200}};
    for (unsigned i = 0; i < sizeof sizes / sizeof sizes[0]; i++) {
        test_geom(sizes[i][0], sizes[i][1]);
        test_screen_only(sizes[i][0], sizes[i][1]);
    }
    test_screen_only(1984, 992);
    test_screen_only(200, 90);
    test_look_text();
    test_term_draw();
    test_partial(1000, 440, 0);
    test_partial(1600, 900, 0);
    test_partial(1280, 700, 1);
    if (argc > 1) {
        skin_state_t idle = {.hover = SKIN_NONE, .input = SKIN_INPUT_MIC, .button_down = SKIN_NONE, .out_level = 0.6};
        skin_state_t used = {.key_down = {0, 1, 0},
                             .enc_ticks = {0, 3, -5},
                             .hover = SKIN_E1,
                             .grid_open = 1,
                             .keys_open = 1,
                             .crow_open = 1,
                             .button_down = SKIN_GRID,
                             .out_level = 0.8,
                             .toast = "input: SYS"};
        skin_state_t toast = {.hover = SKIN_NONE,
                              .input = SKIN_INPUT_SYSTEM,
                              .arc_open = 1,
                              .toast = "3 files to dust/audio",
                              .out_level = 0.3,
                              .out_muted = 1};
        render(argv[1], 2000, 880, &idle, "");
        render(argv[1], 2000, 880, &used, "_used");
        render(argv[1], 1000, 440, &idle, "");
        render(argv[1], 1000, 440, &toast, "_toast");
        // the plugin: its window open, the input on PLUG
        skin_state_t plug = {.hover = SKIN_NONE, .input = SKIN_INPUT_PLUG, .plug_open = 1, .button_down = SKIN_NONE,
                             .out_level = 0.6};
        render(argv[1], 1000, 440, &plug, "_plug");
        render(argv[1], 1984, 992, &idle, "_screen");
        render(argv[1], 1000, 440, &toast, "_screen_toast");
        // TERM, each palette; then green without glow, and screen only
        for (int p = 0; p < SKIN_PALETTES; p++) {
            skin_look_t l = {1, p, 1};
            skin_set_look(&l);
            char tag[64];
            snprintf(tag, sizeof tag, "_term_%s", skin_palette_name(p));
            render(argv[1], 1000, 440, p == 1 ? &used : p == 2 ? &toast : &idle, tag);
            render(argv[1], 2000, 880, &idle, tag);
            if (p == SKIN_PALETTE_GREEN) {
                render(argv[1], 1000, 440, &plug, "_term_plug");
            }
        }
        skin_look_t l = {1, SKIN_PALETTE_GREEN, 0};
        skin_set_look(&l);
        render(argv[1], 1000, 440, &idle, "_term_green_noglow");
        l.glow = 1;
        skin_set_look(&l);
        render(argv[1], 1984, 992, &toast, "_screen_term_green");
        l = skin_look_default();
        skin_set_look(&l);
    }
    printf("%s: %d failures\n", failures ? "FAILED" : "ok", failures);
    return failures != 0;
}
