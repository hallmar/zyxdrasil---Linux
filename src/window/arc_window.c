// The virtual arc's window and device: see arc_window.h.

#include "arc_window.h"

#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

#include "arc_view.h"
#include "pane.h"
#include "vdevice.h"

#define ARC_CALLED "monome arc virtual"
#define ARC_SERIAL "m1000004"

// steps in one turn of a knob (an arc's own), and for one notch of the wheel
#define TURN_STEPS 1024.0
#define WHEEL_STEPS 8.0

static struct {
    grid_owner_t owner;
    look_t look;

    vdevice_t *device;
    atomic_bool lights_new;
    mext_t lights;

    pane_t pane;
    arc_view_t view;
    bool dirty;

    double turns[ARC_KNOBS]; // how far each knob has turned, for its mark
    double rest[ARC_KNOBS];  // steps turned short of a whole one
    int pushed;              // bit n: knob n held down by the right button
    int dragged;             // the knob the left button turns; -1 for none
    double angle;            // where the mouse was round it
} a = {.dragged = -1};

// --- the device ----------------------------------------------------------------------------

static void lights_changed(void *context) {
    (void)context;
    if (!atomic_exchange(&a.lights_new, true) && a.owner.wake != NULL) {
        a.owner.wake();
    }
}

static bool device_open(void) {
    a.device = vdevice_open(ARC_CALLED, ARC_SERIAL, 0, 0, ARC_KNOBS, lights_changed, NULL);
    if (a.device == NULL) {
        return false;
    }
    vdevice_lights(a.device, &a.lights);
    if (a.owner.plug != NULL) {
        a.owner.plug(vdevice_path(a.device), ARC_CALLED);
    }
    return true;
}

static void device_close(void) {
    if (a.device == NULL) {
        return;
    }
    if (a.owner.unplug != NULL) {
        a.owner.unplug(vdevice_path(a.device));
    }
    vdevice_close(a.device);
    a.device = NULL;
}

// --- the knobs -----------------------------------------------------------------------------

// steps (any fraction) for knob n: whole ones go to norns, the rest waits for more
static void turn(int n, double steps) {
    a.rest[n] += steps;
    int whole = (int)a.rest[n];
    if (whole == 0) {
        return;
    }
    a.rest[n] -= whole;
    vdevice_turn(a.device, n, whole);
    a.turns[n] += whole / TURN_STEPS;
    a.dirty = true;
}

static void push(int n, bool down) {
    bool was = (a.pushed >> n & 1) != 0;
    if (was == down) {
        return;
    }
    a.pushed = down ? a.pushed | 1 << n : a.pushed & ~(1 << n);
    vdevice_push(a.device, n, down);
    a.dirty = true;
}

// the arc keeps the mouse while a knob turns, also outside its window
static void hold_mouse(bool hold) {
    SDL_CaptureMouse(hold ? SDL_TRUE : SDL_FALSE);
}

static void let_go_pushes(void) {
    for (int knob = 0; knob < ARC_KNOBS; knob++) {
        push(knob, false);
    }
}

static void let_go(void) {
    let_go_pushes();
    if (a.dragged >= 0) {
        hold_mouse(false);
    }
    a.dragged = -1;
}

static double finer(void) {
    return (SDL_GetModState() & KMOD_SHIFT) ? 0.25 : 1;
}

// the mouse's angle round knob n, and how far from its middle (in squares)
static double angle_round(int n, double x, double y, double *away) {
    double cx, cy;
    arc_view_centre(&a.view, n, &cx, &cy);
    *away = hypot(x - cx, y - cy) / (a.view.cell > 0 ? a.view.cell : 1);
    return atan2(y - cy, x - cx);
}

static void button(const SDL_MouseButtonEvent *b) {
    double x, y;
    pane_pixels(&a.pane, b->x, b->y, &x, &y);
    int n = arc_view_ring_at(&a.view, x, y);
    bool down = b->type == SDL_MOUSEBUTTONDOWN;
    if (b->button == SDL_BUTTON_LEFT) {
        if (down && n >= 0 && a.dragged < 0) {
            double away;
            a.dragged = n;
            a.angle = angle_round(n, x, y, &away);
            hold_mouse(true);
        } else if (!down && a.dragged >= 0) {
            a.dragged = -1;
            hold_mouse(false);
        }
    } else if (b->button == SDL_BUTTON_RIGHT) {
        if (down && n >= 0) {
            push(n, true);
        } else if (!down) {
            let_go_pushes();
        }
    }
}

static void motion(const SDL_MouseMotionEvent *m) {
    if (a.dragged < 0) {
        return;
    }
    double x, y, away;
    pane_pixels(&a.pane, m->x, m->y, &x, &y);
    double now = angle_round(a.dragged, x, y, &away);
    // right by the middle the angle jumps about: wait for the mouse to move out again
    if (away < 0.05) {
        return;
    }
    double by = remainder(now - a.angle, 2 * M_PI);
    a.angle = now;
    turn(a.dragged, by / (2 * M_PI) * TURN_STEPS * finer());
}

static void wheel(const SDL_MouseWheelEvent *e) {
    double x, y;
    pane_pixels(&a.pane, e->mouseX, e->mouseY, &x, &y);
    int n = arc_view_ring_at(&a.view, x, y);
    double notches = e->preciseY != 0 ? e->preciseY : e->y;
    if (e->direction == SDL_MOUSEWHEEL_FLIPPED) {
        notches = -notches;
    }
    if (n >= 0) {
        turn(n, notches * WHEEL_STEPS * finer());
    }
}

// --- from window.c ---------------------------------------------------------------------------

void arc_window_init(grid_owner_t owner) {
    a.owner = owner;
}

bool arc_window_is_open(void) {
    return a.pane.sdl != NULL;
}

bool arc_window_toggle(look_t look) {
    if (a.pane.sdl != NULL) {
        let_go();
        device_close();
        pane_close(&a.pane);
        return true;
    }
    a.look = look;
    int w, h;
    arc_view_start_size(&w, &h);
    if (!pane_open(&a.pane, "Zyxdrasil arc", w, h)) {
        fprintf(stderr, "arc: no window (%s)\n", SDL_GetError());
        return false;
    }
    a.view = arc_view_fit(a.pane.w, a.pane.h);
    memset(a.turns, 0, sizeof a.turns);
    memset(a.rest, 0, sizeof a.rest);
    a.pushed = 0;
    a.dragged = -1;
    if (!device_open()) {
        pane_close(&a.pane);
        return false;
    }
    a.dirty = true;
    return true;
}

bool arc_window_handle(const SDL_Event *e) {
    if (a.pane.sdl == NULL) {
        return false;
    }
    switch (e->type) {
    case SDL_MOUSEBUTTONDOWN:
    case SDL_MOUSEBUTTONUP:
        if (e->button.windowID != a.pane.id) {
            // a drag that left the window ends wherever the button comes up
            if (e->type == SDL_MOUSEBUTTONUP && a.dragged >= 0 && e->button.button == SDL_BUTTON_LEFT) {
                a.dragged = -1;
                hold_mouse(false);
            }
            return false;
        }
        button(&e->button);
        return true;
    case SDL_MOUSEMOTION:
        if (e->motion.windowID != a.pane.id && a.dragged < 0) {
            return false;
        }
        motion(&e->motion);
        return true;
    case SDL_MOUSEWHEEL:
        if (e->wheel.windowID != a.pane.id) {
            return false;
        }
        wheel(&e->wheel);
        return true;
    case SDL_WINDOWEVENT:
        if (e->window.windowID != a.pane.id) {
            return false;
        }
        switch (e->window.event) {
        case SDL_WINDOWEVENT_CLOSE:
            arc_window_toggle(a.look);
            break;
        case SDL_WINDOWEVENT_FOCUS_LOST:
            let_go();
            break;
        case SDL_WINDOWEVENT_SIZE_CHANGED:
        case SDL_WINDOWEVENT_EXPOSED:
            a.dirty = true;
            break;
        default:
            break;
        }
        return true;
    default:
        return false;
    }
}

void arc_window_lights(void) {
    if (!atomic_exchange(&a.lights_new, false) || a.device == NULL) {
        return;
    }
    vdevice_lights(a.device, &a.lights);
    a.dirty = true;
}

void arc_window_look(look_t look) {
    a.look = look;
    a.dirty = true;
}

void arc_window_render(void) {
    if (a.pane.sdl == NULL) {
        return;
    }
    if (pane_fit(&a.pane)) {
        a.view = arc_view_fit(a.pane.w, a.pane.h);
        a.dirty = true;
    }
    if (a.pane.image == NULL || !a.dirty) {
        return;
    }
    a.dirty = false;
    arc_view_paint(a.pane.cr, &a.view, a.look, &a.lights, a.turns, a.pushed);
    pane_show(&a.pane);
}

void arc_window_stop(void) {
    pane_close(&a.pane);
}
