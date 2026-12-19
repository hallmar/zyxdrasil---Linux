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
//   _norns.window_look()                       -> the colour's name
//   _norns.window_look(color)                  sets it ("white", "orange", "green", "blue")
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
// the audio meter at the column's top (DSP, DROP: src/audio/meter.h) is fed from here, four
// samples a second; a dropout goes into the log, and a click on the meter sets DROP to 0.
// the virtual grid (grid_window.h) is plugged into norns' device list as a grid on USB is.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <chrono>
#include <condition_variable>
#include <mutex>
#include <thread>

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
#include "meter.h"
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
//// the audio meter (DSP, DROP): its own thread samples the graph's load and dropouts
//// (input_router_load) into meter.h and hands the window what it should show

namespace {
std::mutex meter_lock; // all of these
std::condition_variable meter_wake;
bool meter_stop = false;
std::thread meter_thread;
meter_t meter;
window_meter_t meter_shown = {-2, 0, false, false}; // what the window has
long meter_sent_ms = 0;
unsigned meter_unlogged = 0; // dropouts not in the log yet
long meter_logged_ms = -1000000;
} // namespace

static long now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

// under meter_lock: to the window when it shows something new (a new DSP figure at most
// once a second: it moves all the time), or anyway
static void meter_show(long now, bool anyway) {
    meter_view_t v = meter_view(&meter, now);
    window_meter_t m = {v.dsp, v.drops, v.dsp_high, v.drop_fresh};
    bool other = m.drops != meter_shown.drops || m.dsp_high != meter_shown.dsp_high ||
                 m.drop_fresh != meter_shown.drop_fresh || (m.dsp < 0) != (meter_shown.dsp < 0);
    bool dsp_moved = m.dsp != meter_shown.dsp && now - meter_sent_ms >= 1000;
    if (anyway || other || dsp_moved) {
        window_set_meter(m);
        meter_shown = m;
        meter_sent_ms = now;
    }
}

// under meter_lock: dropouts into the log, at most a line a second (an overload brings dozens)
static void meter_log(long now, int dsp) {
    if (meter_unlogged == 0 || now - meter_logged_ms < 1000) {
        return;
    }
    char when[16] = "";
    time_t t = time(NULL);
    struct tm tm;
    if (localtime_r(&t, &tm) != NULL) {
        strftime(when, sizeof when, "%H:%M:%S", &tm);
    }
    fprintf(stderr, "audio: %u dropout%s at %s, DSP %d%%\n", meter_unlogged, meter_unlogged == 1 ? "" : "s", when,
            dsp);
    meter_unlogged = 0;
    meter_logged_ms = now;
}

static void meter_main(void) {
    std::unique_lock<std::mutex> g(meter_lock);
    while (!meter_stop) {
        meter_wake.wait_for(g, std::chrono::milliseconds(250));
        if (meter_stop) {
            break;
        }
        long now = now_ms();
        float load = 0;
        unsigned drops = 0;
        if (input_router_load(&load, &drops)) {
            meter_unlogged += meter_sample(&meter, load, drops, now);
        }
        meter_log(now, meter_view(&meter, now).dsp);
        meter_show(now, false);
    }
}

static void meter_start(void) {
    std::lock_guard<std::mutex> g(meter_lock);
    meter_init(&meter);
    meter_stop = false;
    meter_thread = std::thread(meter_main);
}

static void meter_end(void) {
    {
        std::lock_guard<std::mutex> g(meter_lock);
        meter_stop = true;
    }
    meter_wake.notify_all();
    if (meter_thread.joinable()) {
        meter_thread.join();
    }
}

// a click on the meter: DROP is 0 again
static void meter_click(void) {
    std::lock_guard<std::mutex> g(meter_lock);
    long now = now_ms();
    meter_unlogged = 0;
    meter_reset(&meter);
    meter_show(now, true);
    fprintf(stderr, "audio: DROP set to 0\n");
}

static void send_control(const char *what, double value) {
    if (strcmp(what, "meter") == 0) {
        meter_click();
        return;
    }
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

// _norns.window_look([color]): the colour, after setting it when given one it knows
static int lua_window_look(lua_State *l) {
    look_t look = window_look();
    if (lua_gettop(l) >= 1) {
        int c = look_color_find(lua_tostring(l, 1));
        if (c >= 0) {
            look.color = c;
            window_set_look(look);
        }
    }
    lua_pushstring(l, look_color_name(look.color));
    return 1;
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
    meter_start();
    return 0;
}

static void screen_destroy(matron_io_t *io) {
    (void)io;
    meter_end();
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
