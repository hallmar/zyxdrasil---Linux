// A window of its own next to the main one, drawn with cairo: the virtual grid's and arc's
// (a debug build only). On the window's thread, as the main window.

#pragma once

#include <stdbool.h>

#include <SDL2/SDL.h>
#include <cairo.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    SDL_Window *sdl;
    Uint32 id; // SDL's number for it: its events carry it
    SDL_Renderer *renderer;
    SDL_Texture *texture;
    cairo_surface_t *image;
    cairo_t *cr;
    int w, h; // the image, in device pixels
} pane_t;

// opens it, w x h points, resizable, no smaller than a third of that
bool pane_open(pane_t *p, const char *title, int w, int h);
void pane_close(pane_t *p);

// the image made the window's size in device pixels; true when it was made new (all of
// it is to be drawn), false when it is as it was. on failure the image is NULL
bool pane_fit(pane_t *p);

// what was drawn on the canvas, shown
void pane_show(pane_t *p);

// a point of an event (points) in device pixels
void pane_pixels(const pane_t *p, int x, int y, double *px, double *py);

// the window's size for w x h points, keeping its scale (a new shape, as wide a unit)
void pane_reshape(pane_t *p, int from_w, int from_h, int to_w, int to_h);

#ifdef __cplusplus
}
#endif
