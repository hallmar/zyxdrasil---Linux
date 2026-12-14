// Zyxdrasil's window in norns: the "screen:sdl" and "input:sdl" slots of norns'
// hardware/io.cc, chosen in matronrc.lua. norns' own files for these slots
// (hardware/screen/sdl.cc, hardware/input/sdl.cc) don't build in norns 3, so the build
// compiles this file instead.
//
//   _boot.add_io('screen:sdl', {scale = 6})   the window, each screen pixel 6x6 to start
//   _boot.add_io('input:sdl', {})             the keyboard into norns (window/keymap.h)

#include <stdint.h>
#include <stdio.h>

#include <cairo.h>
#include <lauxlib.h>
#include <lua.h>

#include "event_custom.h"
#include "event_types.h"
#include "events.h"
#include "hardware/input/inputs.h"
#include "hardware/io.h"
#include "hardware/screen/screens.h"

#include "window.h"

#define WINDOW_TITLE "Zyxdrasil"
#define DEFAULT_SCALE 6

//// from the window to norns (on the window's thread: everything goes through norns' event
//// queue, and Lua runs on norns' own thread)

static void send_key(int n, int z) {
    union event_data *ev = event_data_new(EVENT_KEY);
    ev->key.n = n;
    ev->key.val = z;
    event_post(ev);
}

static void send_enc(int n, int delta) {
    union event_data *ev = event_data_new(EVENT_ENC);
    ev->enc.n = n;
    ev->enc.delta = delta;
    event_post(ev);
}

// calls a Lua function (on the stack, with its n arguments above it); false when it isn't
// one or fails
static bool call(lua_State *l, int nargs, const char *what) {
    if (!lua_isfunction(l, -1 - nargs)) {
        lua_pop(l, 1 + nargs);
        return false;
    }
    if (lua_pcall(l, nargs, 0, 0) != LUA_OK) {
        fprintf(stderr, "window: %s: %s\n", what, lua_tostring(l, -1));
        lua_pop(l, 1);
        return false;
    }
    return true;
}

// a key for norns' keyboard, as a USB keyboard's: keyboard.process(EV_KEY, code, value)
static void keyboard_weave(lua_State *l, void *value, void *context) {
    (void)context;
    intptr_t v = (intptr_t)value;
    int top = lua_gettop(l);
    lua_getglobal(l, "keyboard");
    if (lua_istable(l, -1)) {
        lua_getfield(l, -1, "process");
        lua_pushinteger(l, 1); // EV_KEY
        lua_pushinteger(l, v >> 2);
        lua_pushinteger(l, v & 3);
        call(l, 3, "keyboard.process");
    }
    lua_settop(l, top);
}

static struct event_custom_ops keyboard_ops = {
    .type_name = "window keyboard",
    .weave = keyboard_weave,
    .free = NULL,
};

static void send_keyboard(int code, int value) {
    event_post(event_custom_new(&keyboard_ops, (void *)(intptr_t)((code << 2) | (value & 3)), NULL));
}

// the close button: norns.shutdown(), as SLEEP: the state is saved, the script cleans up,
// and norns quits (patches/norns: the "shutdown" action quits). before norns' Lua is up, or
// at a second click, it quits straight away
static void close_weave(lua_State *l, void *value, void *context) {
    (void)value;
    (void)context;
    static bool closing = false;
    int top = lua_gettop(l);
    bool done = false;
    if (!closing) {
        closing = true;
        lua_getglobal(l, "norns");
        if (lua_istable(l, -1)) {
            lua_getfield(l, -1, "shutdown");
            done = call(l, 0, "norns.shutdown");
        }
    }
    lua_settop(l, top);
    if (!done) {
        event_post(event_data_new(EVENT_QUIT));
    }
}

static struct event_custom_ops close_ops = {
    .type_name = "window close",
    .weave = close_weave,
    .free = NULL,
};

static void send_close(void) {
    event_post(event_custom_new(&close_ops, NULL, NULL));
}

static const window_events_t events = {
    .key = send_key,
    .enc = send_enc,
    .keyboard = send_keyboard,
    .close = send_close,
};

//// screen:sdl

typedef struct {
    int scale;
} screen_priv_t;

// the frame norns draws into (screen.cc), bound once at its start
static cairo_surface_t *source = NULL;

static int screen_config(matron_io_t *io, lua_State *l) {
    screen_priv_t *priv = (screen_priv_t *)io->data;
    priv->scale = DEFAULT_SCALE;
    if (lua_istable(l, 2)) {
        lua_getfield(l, 2, "scale");
        if (lua_isinteger(l, -1)) {
            priv->scale = (int)lua_tointeger(l, -1);
        }
        lua_pop(l, 1);
    }
    return 0;
}

static int screen_setup(matron_io_t *io) {
    matron_fb_t *fb = (matron_fb_t *)io;
    // screen.cc draws into its own surface and hands it over in bind
    fb->cairo = NULL;
    fb->surface = NULL;
    screen_priv_t *priv = (screen_priv_t *)io->data;
    if (window_start(WINDOW_TITLE, priv->scale, &events) != 0) {
        fprintf(stderr, "window: Zyxdrasil runs without its window\n");
        return -1;
    }
    return 0;
}

static void screen_destroy(matron_io_t *io) {
    (void)io;
    window_stop();
}

static void screen_bind(matron_fb_t *fb, cairo_surface_t *surface) {
    (void)fb;
    source = surface;
}

static void screen_paint(matron_fb_t *fb) {
    (void)fb;
    if (source == NULL) {
        return;
    }
    cairo_surface_flush(source);
    window_frame(cairo_image_surface_get_data(source), cairo_image_surface_get_stride(source));
}

screen_ops_t screen_sdl_ops = {
    .io_ops =
        {
            .name = "screen:sdl",
            .type = IO_SCREEN,
            .data_size = sizeof(screen_priv_t),
            .config = screen_config,
            .setup = screen_setup,
            .destroy = screen_destroy,
        },
    .paint = screen_paint,
    .bind = screen_bind,
};

//// input:sdl: the window's own thread reads the keyboard, so there is nothing to poll

static int keys_config(matron_io_t *io, lua_State *l) {
    (void)io;
    (void)l;
    return 0;
}

static int keys_setup(matron_io_t *io) {
    (void)io;
    window_keys_enable(true);
    return 0;
}

static void keys_destroy(matron_io_t *io) {
    (void)io;
    window_keys_enable(false);
}

static void *keys_poll(void *input) {
    (void)input;
    return NULL;
}

input_ops_t input_sdl_ops = {
    .io_ops =
        {
            .name = "input:sdl",
            .type = IO_INPUT,
            .data_size = 1,
            .config = keys_config,
            .setup = keys_setup,
            .destroy = keys_destroy,
        },
    .poll = keys_poll,
};
