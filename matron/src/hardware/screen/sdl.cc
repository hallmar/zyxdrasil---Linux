#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <SDL2/SDL.h>
#include <cairo.h>
#include <lauxlib.h>

#include "hardware/io.h"
#include "hardware/screen/screens.h"

#ifdef NORNS_LINUX_PC
#include "platform/linux/product.h"
#define SCREEN_PRODUCT LINUX_PRODUCT
#endif
#ifdef SCREEN_PRODUCT
// the device window (platform/linux/sdl_bridge.h)
#define SCREEN_BRIDGE 1
#include "platform/linux/sdl_bridge.h"
#endif

typedef struct _screen_sdl_priv {
    SDL_Window *window;
    SDL_Surface *window_surface;
    SDL_Surface *draw_surface;
    int scale; // {scale = n} in matronrc.lua: read, no longer used (the device window sizes itself)
} screen_sdl_priv_t;

static int screen_sdl_config(matron_io_t *io, lua_State *l);
static int screen_sdl_setup(matron_io_t *io);
static void screen_sdl_destroy(matron_io_t *io);
static void screen_sdl_paint(matron_fb_t *fb);
static void screen_sdl_bind(matron_fb_t *fb, cairo_surface_t *surface);

static void screen_sdl_surface_destroy(void *priv);
static cairo_surface_t *screen_sdl_surface_create(screen_sdl_priv_t *priv);

// the screen thread can still be painting a queued frame while matron's cleanup destroys
// the screen: paint and destroy take turns, and nothing is painted once closed
static pthread_mutex_t paint_lock = PTHREAD_MUTEX_INITIALIZER;
static bool closed = false;

static SDL_Rect windowSize = {
    .x = 0,
    .y = 0,
    .w = 512,
    .h = 256,
};

// positional: g++ has no nested designators (.io_ops.name)
screen_ops_t screen_sdl_ops = {
    {
        "screen:sdl",              // .name
        IO_SCREEN,                 // .type
        sizeof(screen_sdl_priv_t), // .data_size
        screen_sdl_config,         // .config
        screen_sdl_setup,          // .setup
        screen_sdl_destroy,        // .destroy
    },
    screen_sdl_paint, // .paint
    screen_sdl_bind,  // .bind
};

// _boot.add_io('screen:sdl', {scale = 8}) in matronrc.lua: the window's first size
int screen_sdl_config(matron_io_t *io, lua_State *l) {
    screen_sdl_priv_t *priv = (screen_sdl_priv_t *)io->data;
    memset(priv, 0, sizeof(*priv));
    if (lua_istable(l, 2)) {
        lua_getfield(l, 2, "scale");
        if (lua_isinteger(l, -1)) {
            lua_Integer s = lua_tointeger(l, -1);
            if (s < 1) {
                s = 1;
            } else if (s > 32) {
                s = 32;
            }
            priv->scale = (int)s;
        }
        lua_pop(l, 1);
    }
    return 0;
}

int screen_sdl_setup(matron_io_t *io) {
    matron_fb_t *fb = (matron_fb_t *)io;
    fb->surface = screen_sdl_surface_create((screen_sdl_priv_t *)io->data);
    if (!fb->surface) {
        fprintf(stderr, "ERROR (%s) failed to create surface\n", io->ops->name);
        return -1;
    }
    fb->cairo = cairo_create(fb->surface);
    return 0;
}

static void screen_sdl_destroy(matron_io_t *io) {
    matron_fb_t *fb = (matron_fb_t *)io;
    pthread_mutex_lock(&paint_lock);
    closed = true;
    pthread_mutex_unlock(&paint_lock);
    cairo_destroy(fb->cairo);
    cairo_surface_destroy(fb->surface);
}

static void screen_sdl_paint(matron_fb_t *fb) {
    screen_sdl_priv_t *priv = (screen_sdl_priv_t *)fb->io.data;
    pthread_mutex_lock(&paint_lock);
    if (!closed) {
        cairo_paint(fb->cairo);
#ifdef SCREEN_BRIDGE
        sdl_bridge_present(priv->window, priv->draw_surface);
#else
        SDL_BlitScaled(priv->draw_surface, NULL, priv->window_surface, &windowSize);
        SDL_UpdateWindowSurface(priv->window);
#endif
    }
    pthread_mutex_unlock(&paint_lock);
}

static void screen_sdl_bind(matron_fb_t *fb, cairo_surface_t *surface) {
    pthread_mutex_lock(&paint_lock);
    if (!closed) {
        cairo_set_operator(fb->cairo, CAIRO_OPERATOR_SOURCE);
        cairo_set_source_surface(fb->cairo, surface, 0, 0);
    }
    pthread_mutex_unlock(&paint_lock);
}

static void screen_sdl_surface_destroy(void *data) {
    screen_sdl_priv_t *priv = (screen_sdl_priv_t *)data;

    if (priv == NULL) {
        return;
    }
    // window first: a frame still queued for it reads draw_surface
#ifdef SCREEN_BRIDGE
    sdl_bridge_destroy_window(priv->window);
#else
    SDL_DestroyWindow(priv->window);
#endif
    SDL_FreeSurface(priv->draw_surface);
    // priv is io->data: io_destroy_all() frees it
}

static cairo_surface_t *screen_sdl_surface_create(screen_sdl_priv_t *priv) {
    cairo_surface_t *surface;

#ifdef SCREEN_BRIDGE
    // SDL is initialized on the main thread by sdl_bridge_init()
    priv->window = sdl_bridge_create_window(SCREEN_PRODUCT, windowSize.w, windowSize.h);
    priv->window_surface = NULL;
#else
    SDL_Init(SDL_INIT_VIDEO);
    priv->window = SDL_CreateWindow("matron",
                                    SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, windowSize.w, windowSize.h,
                                    SDL_WINDOW_SHOWN | SDL_WINDOW_ALLOW_HIGHDPI);
    priv->window_surface = SDL_GetWindowSurface(priv->window);
#endif
    priv->draw_surface = SDL_CreateRGBSurface(0,
                                              128, 64,
                                              16, 0xf800, 0x000007e0, 0x0000001f,
                                              0);
    surface = cairo_image_surface_create_for_data((unsigned char *)priv->draw_surface->pixels,
                                                  CAIRO_FORMAT_RGB16_565, priv->draw_surface->w, priv->draw_surface->h,
                                                  cairo_format_stride_for_width(CAIRO_FORMAT_RGB16_565, priv->draw_surface->w));
    cairo_surface_set_user_data(surface, NULL, priv, &screen_sdl_surface_destroy);

    return surface;
}
