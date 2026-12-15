// The virtual arc, in a debug build only (debug_build.h): a window of its own (arc_view.h)
// and the device norns sees (src/grid/vdevice.h), an arc of four rings with push buttons.
// window.c opens and closes it (the ARC toggle, F7) and hands it the events of its window;
// everything here runs on the window's thread.
//
//   mouse   drag round a knob to turn it (clockwise is up; one turn of the mouse is one
//           turn of the knob, 1024 steps; Shift: a quarter of that); the wheel over a knob
//           turns it too. The right button pushes a knob, held while the button is
//
// norns is told through the owner's plug / unplug, as for the grid (grid_window.h), and
// sees an arc named "monome arc virtual" (norns takes a monome device for an arc only
// when its name starts "monome arc").

#pragma once

#include <stdbool.h>

#include <SDL2/SDL.h>

#include "debug_build.h"
#include "grid_window.h"
#include "look.h"

#ifdef __cplusplus
extern "C" {
#endif

#if ZYXDRASIL_DEBUG

void arc_window_init(grid_owner_t owner);
bool arc_window_toggle(look_t look);
bool arc_window_is_open(void);
bool arc_window_handle(const SDL_Event *e);
void arc_window_lights(void);
void arc_window_look(look_t look);
void arc_window_render(void);
void arc_window_stop(void);

#else // no arc: arc_window.c isn't built, and these do nothing

static inline void arc_window_init(grid_owner_t owner) {
    (void)owner;
}
static inline bool arc_window_toggle(look_t look) {
    (void)look;
    return false;
}
static inline bool arc_window_is_open(void) {
    return false;
}
static inline bool arc_window_handle(const SDL_Event *e) {
    (void)e;
    return false;
}
static inline void arc_window_lights(void) {}
static inline void arc_window_look(look_t look) {
    (void)look;
}
static inline void arc_window_render(void) {}
static inline void arc_window_stop(void) {}

#endif

#ifdef __cplusplus
}
#endif
