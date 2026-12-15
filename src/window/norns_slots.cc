// Zyxdrasil's window in norns: the "screen:sdl" and "input:sdl" slots of norns'
// hardware/io.cc, chosen in matronrc.lua. norns' own files for these slots
// (hardware/screen/sdl.cc, hardware/input/sdl.cc) don't build in norns 3, so the build
// compiles this file instead.
//
//   _boot.add_io('screen:sdl', {})   the window (window.h)
//   _boot.add_io('input:sdl', {})    the keyboard into norns (keymap.h)
//
// and for Lua (SYSTEM > LOOK, core/menu/look.lua; the audio controls,
// core/zyxdrasil_audio.lua):
//   _norns.window_look()                       -> term, palette, glow
//   _norns.window_look(term, palette, glow)    sets it (palette "green", "amber", "modern")
//   _norns.window_audio(input, plugin, out, muted)  how the audio controls are: input "off",
//                                              "mic", "sys" or "plug"; out 0-1
//   _norns.window_message(text[, ms])          a short message over the screen
//   _norns.window_grid([open])                 the virtual grid's window: open or not;
//                                              with true / false, opens / closes it (a
//                                              debug build only: debug_build.h)
//   _norns.window_arc([open])                  the same for the virtual arc
//   _norns.window_control(what, value)         Lua's own: the window calls it when an audio
//                                              control is used (window.h)
// with the INPUT switch (src/audio/audio_lua.h) and the plugin host (src/rack/rack_link.h).
// the virtual grid (grid_window.h) is plugged into norns' device list as a grid on USB is.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <cairo.h>
#include <lauxlib.h>
#include <lua.h>

#include "device_list.h"
#include "event_custom.h"
#include "event_types.h"
#include "events.h"
#include "hardware/input/inputs.h"
#include "hardware/io.h"
#include "hardware/screen/screens.h"

#include "audio_lua.h"
#include "call.h"
#include "debug_build.h"
#include "input_router.h"
#include "paint.h"
#include "rack_link.h"
#include "window.h"

#define WINDOW_TITLE "Zyxdrasil"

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

// an audio control: _norns.window_control(what, value)
static void send_control(const char *what, double value) {
    char number[32];
    snprintf(number, sizeof number, "%.6g", value);
    const char *args[] = {what, number};
    norns_call("window_control", 2, args);
}

#if ZYXDRASIL_DEBUG
// the virtual grid or arc, as norns' device monitor adds one on USB: libmonome opens it before
// this returns (norns then takes libmonome's name for it, so the name it is given here is
// norns' to free)
static void device_plug(const char *path, const char *name) {
    char *norns_name = strdup(name);
    dev_list_add(DEV_TYPE_MONOME, path, norns_name, NULL);
}

// returns once norns has closed it
static void device_unplug(const char *gone) {
    dev_list_remove(DEV_TYPE_MONOME, gone);
}
#endif

static const window_events_t events = {
    .key = send_key,
    .enc = send_enc,
    .keyboard = send_keyboard,
    .close = send_close,
    .control = send_control,
#if ZYXDRASIL_DEBUG
    .device_plug = device_plug,
    .device_unplug = device_unplug,
#endif
};

//// for Lua

// _norns.window_look([term, palette, glow]): the look, after setting it when given
static int lua_window_look(lua_State *l) {
    look_t look = window_look();
    if (lua_gettop(l) >= 3) {
        look.term = lua_toboolean(l, 1);
        int p = look_palette_find(lua_tostring(l, 2));
        if (p >= 0) {
            look.palette = p;
        }
        look.glow = lua_toboolean(l, 3);
        window_set_look(look);
        look = look_valid(look);
    }
    lua_pushboolean(l, look.term);
    lua_pushstring(l, look_palette_name(look.palette));
    lua_pushboolean(l, look.glow);
    return 3;
}

// _norns.window_audio(input, plugin, out, muted)
static int lua_window_audio(lua_State *l) {
    int shown = INPUT_OFF;
    switch (route_find(luaL_checkstring(l, 1))) {
    case ROUTE_MIC: shown = INPUT_MIC; break;
    case ROUTE_SYS: shown = INPUT_SYS; break;
    case ROUTE_PLUG: shown = INPUT_PLUG; break;
    default: break;
    }
    window_audio_t a = {
        .input = shown,
        .plugin = lua_toboolean(l, 2) != 0,
        .out_level = luaL_checknumber(l, 3),
        .muted = lua_toboolean(l, 4) != 0,
    };
    window_set_audio(a);
    return 0;
}

// _norns.window_message(text[, ms])
static int lua_window_message(lua_State *l) {
    window_message(luaL_checkstring(l, 1), (int)luaL_optinteger(l, 2, 0));
    return 0;
}

#if ZYXDRASIL_DEBUG
// what [open] asks for: -1 nothing (none or nil), 1 open, 0 close. a number is 0 or not, as
// norns' own 0 / 1 settings (in Lua 0 is true)
static int wanted(lua_State *l) {
    if (lua_isnoneornil(l, 1)) {
        return -1;
    }
    if (lua_type(l, 1) == LUA_TNUMBER) {
        return lua_tonumber(l, 1) != 0 ? 1 : 0;
    }
    return lua_toboolean(l, 1) ? 1 : 0;
}

// _norns.window_grid([open]): whether it is open (before a change asked for here is made)
static int lua_window_grid(lua_State *l) {
    lua_pushboolean(l, window_grid(wanted(l)));
    return 1;
}

// _norns.window_arc([open]): the same for the virtual arc
static int lua_window_arc(lua_State *l) {
    lua_pushboolean(l, window_arc(wanted(l)));
    return 1;
}
#endif

// on Lua's thread: the functions into _norns
static void functions_weave(lua_State *l, void *value, void *context) {
    (void)value;
    (void)context;
    int top = lua_gettop(l);
    lua_getglobal(l, "_norns");
    if (lua_istable(l, -1)) {
        lua_pushcfunction(l, lua_window_look);
        lua_setfield(l, -2, "window_look");
        lua_pushcfunction(l, lua_window_audio);
        lua_setfield(l, -2, "window_audio");
        lua_pushcfunction(l, lua_window_message);
        lua_setfield(l, -2, "window_message");
#if ZYXDRASIL_DEBUG
        lua_pushcfunction(l, lua_window_grid);
        lua_setfield(l, -2, "window_grid");
        lua_pushcfunction(l, lua_window_arc);
        lua_setfield(l, -2, "window_arc");
#endif
        audio_lua_register(l);
        rack_link_register(l);
    }
    lua_settop(l, top);
    // the plugin host's link, now that Lua can hear what it says
    rack_link_start();
}

static struct event_custom_ops functions_ops = {
    .type_name = "window functions",
    .weave = functions_weave,
    .free = NULL,
};

//// screen:sdl

// the frame norns draws into (screen.cc), bound once at its start
static cairo_surface_t *source = NULL;

static int screen_config(matron_io_t *io, lua_State *l) {
    (void)io;
    (void)l;
    return 0;
}

static int screen_setup(matron_io_t *io) {
    matron_fb_t *fb = (matron_fb_t *)io;
    // screen.cc draws into its own surface and hands it over in bind
    fb->cairo = NULL;
    fb->surface = NULL;
    // norns' Lua is not up yet: its event loop hands this over when it is (the audio's
    // functions are there with or without the window)
    event_post(event_custom_new(&functions_ops, NULL, NULL));
    // the look and F10 are kept in the home (the launcher's, Zyxdrasil's home)
    if (window_start(WINDOW_TITLE, getenv("HOME"), &events) != 0) {
        fprintf(stderr, "window: Zyxdrasil runs without its window\n");
        return -1;
    }
    return 0;
}

static void screen_destroy(matron_io_t *io) {
    (void)io;
    window_stop();
    audio_lua_stop();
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
            .data_size = 1,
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
