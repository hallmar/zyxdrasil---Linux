// The virtual grid's window and device: see grid_window.h.

#include "grid_window.h"

#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

#include <cairo.h>

#include "grid_view.h"
#include "vdevice.h"

#define GRID_NAME "virtual grid"
#define GRID_SERIAL "m1000001" // one for every size, so norns keeps it in the same slot

static struct {
    char home[1024];
    grid_owner_t owner;
    look_t look;
    int size; // GRID_*

    vdevice_t *device;
    atomic_bool lights_new;
    mext_t lights;

    SDL_Window *sdl;
    Uint32 id; // SDL's number for the window
    SDL_Renderer *renderer;
    SDL_Texture *texture;
    cairo_surface_t *canvas;
    cairo_t *cr;
    grid_view_t view;
    bool dirty;

    // keys down: GRID_HELD (the mouse) and GRID_LATCHED, [row][col]
    uint8_t held[MEXT_SIDE_MAX][MEXT_SIDE_MAX];
    int mouse_col, mouse_row; // the key the left button holds; -1 for none
    bool left_down;           // the left button went down in the window
    int size_pressed;         // the size the button went down on; -1 for none
    int size_hover;
} g = {.mouse_col = -1, .mouse_row = -1, .size_pressed = -1, .size_hover = -1};

// --- .vgrid-size ---------------------------------------------------------------------------

static void size_file(char *path, size_t room) {
    snprintf(path, room, "%s/.vgrid-size", g.home[0] ? g.home : ".");
}

static int size_load(void) {
    char path[1100], text[16] = "";
    size_file(path, sizeof path);
    FILE *f = fopen(path, "r");
    if (f != NULL) {
        size_t n = fread(text, 1, sizeof text - 1, f);
        text[n] = '\0';
        fclose(f);
    }
    return grid_size_read(text);
}

static void size_save(int size) {
    char path[1100];
    size_file(path, sizeof path);
    FILE *f = fopen(path, "w");
    if (f != NULL) {
        fprintf(f, "%s\n", grid_size_name(size));
        fclose(f);
    }
}

// --- the device ----------------------------------------------------------------------------

// on the device's thread
static void lights_changed(void *context) {
    (void)context;
    if (!atomic_exchange(&g.lights_new, true) && g.owner.wake != NULL) {
        g.owner.wake();
    }
}

static bool device_open(void) {
    int cols, rows;
    grid_size_keys(g.size, &cols, &rows);
    g.device = vdevice_open(GRID_NAME, GRID_SERIAL, cols, rows, 0, lights_changed, NULL);
    if (g.device == NULL) {
        return false;
    }
    vdevice_lights(g.device, &g.lights);
    memset(g.held, 0, sizeof g.held);
    g.mouse_col = g.mouse_row = -1;
    if (g.owner.plug != NULL) {
        g.owner.plug(vdevice_path(g.device), GRID_NAME);
    }
    return true;
}

// norns lets go first; then the terminal closes (vdevice.h)
static void device_close(void) {
    if (g.device == NULL) {
        return;
    }
    if (g.owner.unplug != NULL) {
        g.owner.unplug(vdevice_path(g.device));
    }
    vdevice_close(g.device);
    g.device = NULL;
}

// --- the keys --------------------------------------------------------------------------------

static void key_down(int col, int row, uint8_t how) {
    if (g.held[row][col] == 0) {
        vdevice_key(g.device, col, row, true);
    }
    g.held[row][col] |= how;
    g.dirty = true;
}

// let go of it altogether (a latch too)
static void key_up(int col, int row) {
    if (g.held[row][col] != 0) {
        vdevice_key(g.device, col, row, false);
    }
    g.held[row][col] = 0;
    g.dirty = true;
}

static void mouse_let_go(void) {
    if (g.mouse_col >= 0) {
        key_up(g.mouse_col, g.mouse_row);
    }
    g.mouse_col = g.mouse_row = -1;
    g.left_down = false;
    g.size_pressed = -1;
}

// the left button holds the key under it, and only that one
static void mouse_to(int col, int row) {
    if (col == g.mouse_col && row == g.mouse_row) {
        return;
    }
    if (g.mouse_col >= 0) {
        key_up(g.mouse_col, g.mouse_row);
    }
    g.mouse_col = col;
    g.mouse_row = row;
    if (col >= 0) {
        key_down(col, row, GRID_HELD);
    }
}

static void latch(int col, int row) {
    if (g.held[row][col] & GRID_LATCHED) {
        key_up(col, row);
        if (col == g.mouse_col && row == g.mouse_row) {
            g.mouse_col = g.mouse_row = -1;
        }
    } else {
        key_down(col, row, GRID_LATCHED);
    }
}

// --- the window ----------------------------------------------------------------------------

static void pixels(int x, int y, double *px, double *py) {
    int ww = 1, wh = 1;
    SDL_GetWindowSize(g.sdl, &ww, &wh);
    *px = x * (double)g.view.w / (ww > 0 ? ww : 1);
    *py = y * (double)g.view.h / (wh > 0 ? wh : 1);
}

static bool fit(void) {
    int pw = 0, ph = 0;
    if (SDL_GetRendererOutputSize(g.renderer, &pw, &ph) != 0 || pw < 1 || ph < 1) {
        return false;
    }
    if (g.canvas != NULL && pw == g.view.w && ph == g.view.h) {
        return true;
    }
    if (g.cr != NULL) {
        cairo_destroy(g.cr);
        cairo_surface_destroy(g.canvas);
    }
    if (g.texture != NULL) {
        SDL_DestroyTexture(g.texture);
    }
    g.canvas = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    g.cr = cairo_create(g.canvas);
    g.texture = SDL_CreateTexture(g.renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, pw, ph);
    g.view = grid_view_fit(g.size, pw, ph);
    g.dirty = true;
    return g.texture != NULL && cairo_status(g.cr) == CAIRO_STATUS_SUCCESS;
}

static void window_close(void) {
    if (g.cr != NULL) {
        cairo_destroy(g.cr);
        cairo_surface_destroy(g.canvas);
    }
    if (g.texture != NULL) {
        SDL_DestroyTexture(g.texture);
    }
    if (g.renderer != NULL) {
        SDL_DestroyRenderer(g.renderer);
    }
    if (g.sdl != NULL) {
        SDL_DestroyWindow(g.sdl);
    }
    g.cr = NULL;
    g.canvas = NULL;
    g.texture = NULL;
    g.renderer = NULL;
    g.sdl = NULL;
    g.id = 0;
    g.view.w = g.view.h = 0;
}

static bool window_open(void) {
    int w, h;
    grid_view_start_size(g.size, &w, &h);
    g.sdl = SDL_CreateWindow("Zyxdrasil grid", SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, w, h,
                             SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI);
    if (g.sdl == NULL) {
        return false;
    }
    SDL_SetWindowMinimumSize(g.sdl, w / 3, h / 3);
    g.renderer = SDL_CreateRenderer(g.sdl, -1, SDL_RENDERER_PRESENTVSYNC);
    if (g.renderer == NULL) {
        g.renderer = SDL_CreateRenderer(g.sdl, -1, SDL_RENDERER_SOFTWARE);
    }
    g.id = SDL_GetWindowID(g.sdl);
    return g.renderer != NULL && fit();
}

// a new size: a new device in norns, and the window takes the grid's shape
static void resize(int size) {
    if (size == g.size || size < 0) {
        return;
    }
    // as wide a key as now
    int ww, wh, w0, h0, w1, h1;
    SDL_GetWindowSize(g.sdl, &ww, &wh);
    grid_view_start_size(g.size, &w0, &h0);
    grid_view_start_size(size, &w1, &h1);
    double scale = (double)ww / w0;
    mouse_let_go();
    device_close();
    g.size = size;
    size_save(size);
    device_open();
    SDL_SetWindowMinimumSize(g.sdl, w1 / 3, h1 / 3);
    SDL_SetWindowSize(g.sdl, (int)(w1 * scale), (int)(h1 * scale));
    g.view.w = 0; // fit again
    g.dirty = true;
}

// --- from window.c ---------------------------------------------------------------------------

void grid_window_init(const char *home, grid_owner_t owner) {
    snprintf(g.home, sizeof g.home, "%s", home != NULL ? home : "");
    g.owner = owner;
}

bool grid_window_is_open(void) {
    return g.sdl != NULL;
}

bool grid_window_toggle(look_t look) {
    if (g.sdl != NULL) {
        mouse_let_go();
        device_close();
        window_close();
        return true;
    }
    g.look = look;
    g.size = size_load();
    if (!window_open()) {
        fprintf(stderr, "grid: no window (%s)\n", SDL_GetError());
        window_close();
        return false;
    }
    if (!device_open()) {
        window_close();
        return false;
    }
    g.dirty = true;
    return true;
}

static void left_button(int x, int y, bool down) {
    double px, py;
    pixels(x, y, &px, &py);
    int col, row;
    bool on_key = grid_view_key(&g.view, px, py, &col, &row);
    int size = grid_view_size_at(&g.view, px, py);
    if (down) {
        if (on_key && (SDL_GetModState() & KMOD_CTRL)) {
            latch(col, row);
            return;
        }
        g.left_down = true;
        if (on_key) {
            mouse_to(col, row);
        } else {
            g.size_pressed = size;
        }
        return;
    }
    int pressed = g.size_pressed;
    bool was_down = g.left_down;
    mouse_let_go();
    if (was_down && pressed >= 0 && pressed == size) {
        resize(size);
    }
}

static void motion(int x, int y) {
    double px, py;
    pixels(x, y, &px, &py);
    int col = -1, row = -1;
    if (g.left_down && g.size_pressed < 0) {
        if (!grid_view_key(&g.view, px, py, &col, &row)) {
            col = row = -1;
        }
        mouse_to(col, row);
        return;
    }
    int hover = grid_view_size_at(&g.view, px, py);
    if (hover != g.size_hover) {
        g.size_hover = hover;
        g.dirty = true;
    }
}

bool grid_window_handle(const SDL_Event *e) {
    if (g.sdl == NULL) {
        return false;
    }
    switch (e->type) {
    case SDL_MOUSEBUTTONDOWN:
    case SDL_MOUSEBUTTONUP:
        if (e->button.windowID != g.id) {
            return false;
        }
        if (e->button.button == SDL_BUTTON_LEFT) {
            left_button(e->button.x, e->button.y, e->type == SDL_MOUSEBUTTONDOWN);
        } else if (e->button.button == SDL_BUTTON_RIGHT && e->type == SDL_MOUSEBUTTONDOWN) {
            double px, py;
            int col, row;
            pixels(e->button.x, e->button.y, &px, &py);
            if (grid_view_key(&g.view, px, py, &col, &row)) {
                latch(col, row);
            }
        }
        return true;
    case SDL_MOUSEMOTION:
        if (e->motion.windowID != g.id) {
            return false;
        }
        motion(e->motion.x, e->motion.y);
        return true;
    case SDL_MOUSEWHEEL:
        return e->wheel.windowID == g.id;
    case SDL_WINDOWEVENT:
        if (e->window.windowID != g.id) {
            return false;
        }
        switch (e->window.event) {
        case SDL_WINDOWEVENT_CLOSE:
            grid_window_toggle(g.look);
            break;
        case SDL_WINDOWEVENT_FOCUS_LOST:
            // the latched keys stay down; the mouse's goes up
            mouse_let_go();
            break;
        case SDL_WINDOWEVENT_LEAVE:
            if (g.size_hover >= 0) {
                g.size_hover = -1;
                g.dirty = true;
            }
            break;
        case SDL_WINDOWEVENT_SIZE_CHANGED:
        case SDL_WINDOWEVENT_EXPOSED:
            g.dirty = true;
            break;
        default:
            break;
        }
        return true;
    default:
        return false;
    }
}

void grid_window_lights(void) {
    if (!atomic_exchange(&g.lights_new, false) || g.device == NULL) {
        return;
    }
    vdevice_lights(g.device, &g.lights);
    g.dirty = true;
}

void grid_window_look(look_t look) {
    g.look = look;
    g.dirty = true;
}

void grid_window_render(void) {
    if (g.sdl == NULL || !fit() || !g.dirty) {
        return;
    }
    g.dirty = false;
    grid_view_paint(g.cr, &g.view, g.look, &g.lights, (const uint8_t(*)[MEXT_SIDE_MAX])g.held, g.size,
                    g.size_hover);
    cairo_surface_flush(g.canvas);
    SDL_UpdateTexture(g.texture, NULL, cairo_image_surface_get_data(g.canvas), cairo_image_surface_get_stride(g.canvas));
    SDL_RenderClear(g.renderer);
    SDL_RenderCopy(g.renderer, g.texture, NULL, NULL);
    SDL_RenderPresent(g.renderer);
}

void grid_window_stop(void) {
    window_close();
}
