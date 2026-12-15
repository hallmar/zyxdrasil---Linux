// The virtual grid, in a debug build only (debug_build.h): a window of its own
// (grid_view.h) and the device norns sees (src/grid/vdevice.h). window.c opens and closes
// it (the GRID toggle, F6) and hands it the events of its window; everything here runs on
// the window's thread.
//
//   mouse   click a key to press it, held while the button is; drag across keys to play
//           them in turn; right-click or Ctrl-click latches a key down (for chords), and
//           again lets it go; a latched key the left button takes is let go on release
//   switch  64 | 128 | 256 under the plate: the grid's size, kept in the home as .vgrid-size
//
// norns is told through the owner's plug / unplug (norns_slots.cc: dev_list_add and
// dev_list_remove), and sees a grid named "virtual grid".

#pragma once

#include <stdbool.h>

#include <SDL2/SDL.h>

#include "debug_build.h"
#include "look.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    void (*plug)(const char *path, const char *name); // a monome device for norns
    void (*unplug)(const char *path);                 // and gone; it returns once norns let go
    void (*wake)(void); // from the device's thread: the lights changed, call
                        // grid_window_lights() on the window's thread
} grid_owner_t;

#if ZYXDRASIL_DEBUG

// home: where .vgrid-size is kept
void grid_window_init(const char *home, grid_owner_t owner);

// opens it (and plugs the grid into norns) or closes it; false when it can't open
bool grid_window_toggle(look_t look);
bool grid_window_is_open(void);

// an event for the grid's window: true when it was one (and is handled)
bool grid_window_handle(const SDL_Event *e);

// the device's lights changed (after owner.wake)
void grid_window_lights(void);

// the look changed
void grid_window_look(look_t look);

// draws it, if anything changed
void grid_window_render(void);

// the window thread ends (norns is quitting): the window closes. the device stays in norns
// until the process ends, as norns is letting go of everything itself
void grid_window_stop(void);

#else // no grid: grid_window.c isn't built, and these do nothing

static inline void grid_window_init(const char *home, grid_owner_t owner) {
    (void)home;
    (void)owner;
}
static inline bool grid_window_toggle(look_t look) {
    (void)look;
    return false;
}
static inline bool grid_window_is_open(void) {
    return false;
}
static inline bool grid_window_handle(const SDL_Event *e) {
    (void)e;
    return false;
}
static inline void grid_window_lights(void) {}
static inline void grid_window_look(look_t look) {
    (void)look;
}
static inline void grid_window_render(void) {}
static inline void grid_window_stop(void) {}

#endif

#ifdef __cplusplus
}
#endif
