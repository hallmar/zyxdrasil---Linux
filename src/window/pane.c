// A window of its own: see pane.h.

#include "pane.h"


bool pane_open(pane_t *p, const char *title, int w, int h) {
    *p = (pane_t){.sdl = NULL};
    p->sdl = SDL_CreateWindow(title, SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, w, h,
                              SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI);
    if (p->sdl == NULL) {
        return false;
    }
    SDL_SetWindowMinimumSize(p->sdl, w / 3, h / 3);
    p->renderer = SDL_CreateRenderer(p->sdl, -1, SDL_RENDERER_PRESENTVSYNC);
    if (p->renderer == NULL) {
        p->renderer = SDL_CreateRenderer(p->sdl, -1, SDL_RENDERER_SOFTWARE);
    }
    p->id = SDL_GetWindowID(p->sdl);
    if (p->renderer == NULL) {
        pane_close(p);
        return false;
    }
    pane_fit(p);
    if (p->image == NULL) {
        pane_close(p);
        return false;
    }
    return true;
}

static void drop_canvas(pane_t *p) {
    if (p->cr != NULL) {
        cairo_destroy(p->cr);
        cairo_surface_destroy(p->image);
    }
    if (p->texture != NULL) {
        SDL_DestroyTexture(p->texture);
    }
    p->cr = NULL;
    p->image = NULL;
    p->texture = NULL;
    p->w = p->h = 0;
}

void pane_close(pane_t *p) {
    drop_canvas(p);
    if (p->renderer != NULL) {
        SDL_DestroyRenderer(p->renderer);
    }
    if (p->sdl != NULL) {
        SDL_DestroyWindow(p->sdl);
    }
    *p = (pane_t){.sdl = NULL};
}

bool pane_fit(pane_t *p) {
    int pw = 0, ph = 0;
    if (p->renderer == NULL || SDL_GetRendererOutputSize(p->renderer, &pw, &ph) != 0 || pw < 1 || ph < 1) {
        return false;
    }
    if (p->image != NULL && pw == p->w && ph == p->h) {
        return false;
    }
    drop_canvas(p);
    p->image = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    p->cr = cairo_create(p->image);
    p->texture = SDL_CreateTexture(p->renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, pw, ph);
    if (p->texture == NULL || cairo_status(p->cr) != CAIRO_STATUS_SUCCESS) {
        drop_canvas(p);
        return false;
    }
    p->w = pw;
    p->h = ph;
    return true;
}

void pane_show(pane_t *p) {
    if (p->image == NULL) {
        return;
    }
    cairo_surface_flush(p->image);
    SDL_UpdateTexture(p->texture, NULL, cairo_image_surface_get_data(p->image),
                      cairo_image_surface_get_stride(p->image));
    SDL_RenderClear(p->renderer);
    SDL_RenderCopy(p->renderer, p->texture, NULL, NULL);
    SDL_RenderPresent(p->renderer);
}

void pane_pixels(const pane_t *p, int x, int y, double *px, double *py) {
    int ww = 1, wh = 1;
    SDL_GetWindowSize(p->sdl, &ww, &wh);
    *px = x * (double)p->w / (ww > 0 ? ww : 1);
    *py = y * (double)p->h / (wh > 0 ? wh : 1);
}

void pane_reshape(pane_t *p, int from_w, int from_h, int to_w, int to_h) {
    (void)from_h;
    int ww, wh;
    SDL_GetWindowSize(p->sdl, &ww, &wh);
    double scale = from_w > 0 ? (double)ww / from_w : 1;
    SDL_SetWindowMinimumSize(p->sdl, to_w / 3, to_h / 3);
    SDL_SetWindowSize(p->sdl, (int)(to_w * scale), (int)(to_h * scale));
}
