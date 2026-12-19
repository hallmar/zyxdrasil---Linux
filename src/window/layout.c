// where things are in Zyxdrasil's window: see layout.h.

#include "layout.h"

#include <math.h>

const rect_t LAYOUT_GLASS = {20, 20, 800, 400};
const double LAYOUT_COLUMN_X = 846, LAYOUT_COLUMN_W = 128;

// K left, E right, one row each
const point_t LAYOUT_KEY[3] = {{872, 50}, {872, 110}, {872, 170}};
const point_t LAYOUT_KNOB[3] = {{944, 50}, {944, 110}, {944, 170}};
const double LAYOUT_KEY_R = 12, LAYOUT_KNOB_R = 18;

const double LAYOUT_RULE_Y[2] = {214, 302};

// two by two: GRID ARC, then the input and PLUGIN
const rect_t LAYOUT_TOGGLE[4] = {
    {846, 232, 60, 22},
    {914, 232, 60, 22},
    {846, 264, 60, 22},
    {914, 264, 60, 22},
};

// without GRID and ARC: the input and PLUGIN in one row, halfway between the rules
static const rect_t ALONE[2] = {{846, 247, 60, 22}, {914, 247, 60, 22}};

bool layout_toggle(const layout_t *l, int i, rect_t *r) {
    if (i < 0 || i > 3 || (i < 2 && !l->devices)) {
        return false;
    }
    *r = l->devices ? LAYOUT_TOGGLE[i] : ALONE[i - 2];
    return true;
}

const double LAYOUT_OUT_X0 = 884, LAYOUT_OUT_X1 = 972, LAYOUT_OUT_Y = 330;
const rect_t LAYOUT_MUTE = {846, 352, 128, 22};
const rect_t LAYOUT_COLOR = {846, 394, 128, 18};
const rect_t LAYOUT_METER = {846, 2, 128, 18}; // above K1 and E1 (E1's reach starts at 26)

// how far round a control the mouse still finds it, in units
#define REACH 6
#define RECT_REACH 2

// full screen and F10: the border round the screen, a part of the window's width and height
#define SCREEN_ONLY_MARGIN 0.05

layout_t layout_fit(int w, int h, bool screen_only) {
    layout_t l = {.w = w > 1 ? w : 1, .h = h > 1 ? h : 1, .screen_only = screen_only};
    double ux = (double)l.w / LAYOUT_W, uy = (double)l.h / LAYOUT_H;
    l.unit = ux < uy ? ux : uy;
    l.x0 = (l.w - LAYOUT_W * l.unit) / 2;
    l.y0 = (l.h - LAYOUT_H * l.unit) / 2;

    if (screen_only) {
        l.glass = (box_t){0, 0, l.w, l.h};
        l.column = (box_t){0, 0, 0, 0};
    } else {
        l.glass = (box_t){(int)lround(l.x0 + LAYOUT_GLASS.x * l.unit), (int)lround(l.y0 + LAYOUT_GLASS.y * l.unit),
                          (int)lround(LAYOUT_GLASS.w * l.unit), (int)lround(LAYOUT_GLASS.h * l.unit)};
        // the column: from the gap after the screen to the window's right edge
        int cx = l.glass.x + l.glass.w + 1;
        l.column = (box_t){cx, 0, l.w - cx, l.h};
    }
    // the screen's pixels: as large as fits in the glass, whole device pixels. the screen
    // alone keeps a border round it, SCREEN_ONLY_MARGIN of the window on each side
    int room_w = l.glass.w, room_h = l.glass.h;
    if (screen_only) {
        room_w -= 2 * (int)lround(l.w * SCREEN_ONLY_MARGIN);
        room_h -= 2 * (int)lround(l.h * SCREEN_ONLY_MARGIN);
    }
    int fit = room_w / 128 < room_h / 64 ? room_w / 128 : room_h / 64;
    l.pixel = fit < 1 ? 1 : fit;
    l.sx = l.glass.x + (l.glass.w - 128 * l.pixel) / 2;
    l.sy = l.glass.y + (l.glass.h - 64 * l.pixel) / 2;
    return l;
}

static point_t to_units(const layout_t *l, double x, double y) {
    return (point_t){(x - l->x0) / l->unit, (y - l->y0) / l->unit};
}

static bool near(point_t p, point_t c, double r) {
    return hypot(p.x - c.x, p.y - c.y) <= r;
}

static bool inside(point_t p, rect_t r, double reach) {
    return p.x >= r.x - reach && p.x <= r.x + r.w + reach && p.y >= r.y - reach && p.y <= r.y + r.h + reach;
}

control_t layout_hit(const layout_t *l, double x, double y) {
    if (l->screen_only) {
        return CONTROL_NONE;
    }
    point_t p = to_units(l, x, y);
    if (p.x < LAYOUT_COLUMN_X - 2 * REACH) {
        return CONTROL_NONE;
    }
    for (int i = 0; i < 3; i++) {
        if (near(p, LAYOUT_KEY[i], LAYOUT_KEY_R + REACH)) {
            return CONTROL_K1 + i;
        }
        if (near(p, LAYOUT_KNOB[i], LAYOUT_KNOB_R + REACH)) {
            return CONTROL_E1 + i;
        }
    }
    for (int i = 0; i < 4; i++) {
        rect_t r;
        if (layout_toggle(l, i, &r) && inside(p, r, RECT_REACH)) {
            return CONTROL_GRID + i;
        }
    }
    rect_t out = {LAYOUT_OUT_X0, LAYOUT_OUT_Y - 4, LAYOUT_OUT_X1 - LAYOUT_OUT_X0, 8};
    if (inside(p, out, 8)) {
        return CONTROL_OUT;
    }
    if (inside(p, LAYOUT_MUTE, RECT_REACH)) {
        return CONTROL_MUTE;
    }
    if (inside(p, LAYOUT_COLOR, RECT_REACH)) {
        return CONTROL_COLOR;
    }
    if (inside(p, LAYOUT_METER, RECT_REACH)) {
        return CONTROL_METER;
    }
    return CONTROL_NONE;
}

int layout_wheel_encoder(const layout_t *l, double x, double y) {
    double left = 0, width = l->w;
    if (!l->screen_only) {
        point_t p = to_units(l, x, y);
        if (p.x >= LAYOUT_COLUMN_X - 2 * REACH) {
            int best = 0;
            for (int i = 1; i < 3; i++) {
                if (fabs(p.y - LAYOUT_KNOB[i].y) < fabs(p.y - LAYOUT_KNOB[best].y)) {
                    best = i;
                }
            }
            return best + 1;
        }
        left = l->glass.x;
        width = l->glass.w;
    }
    int third = width > 0 ? (int)floor((x - left) * 3 / width) : 1;
    return third < 0 ? 1 : third > 2 ? 3 : third + 1;
}

double layout_out_value(const layout_t *l, double x) {
    double v = ((x - l->x0) / l->unit - LAYOUT_OUT_X0) / (LAYOUT_OUT_X1 - LAYOUT_OUT_X0);
    return v < 0 ? 0 : v > 1 ? 1 : v;
}
