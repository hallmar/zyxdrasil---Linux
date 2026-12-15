// The INPUT switch for Lua: see audio_lua.h.

#include "audio_lua.h"

#include <lauxlib.h>

#include "input_router.h"

static bool router_up = false;

static int lua_audio_input(lua_State *l) {
    if (lua_gettop(l) >= 1) {
        int mode = route_find(luaL_checkstring(l, 1));
        if (mode < 0) {
            return luaL_error(l, "audio_input: off, mic, sys or plug");
        }
        // the JACK client starts with the first choice (norns' audio is up by then)
        if (!router_up) {
            router_up = input_router_start((route_t)mode) == 0;
        } else {
            input_router_set((route_t)mode);
        }
    }
    lua_pushstring(l, route_name(input_router_mode()));
    return 1;
}

static int lua_audio_now(lua_State *l) {
    int rate = 0, frames = 0;
    if (!input_router_now(&rate, &frames)) {
        lua_pushnil(l);
        lua_pushnil(l);
    } else {
        lua_pushinteger(l, rate);
        lua_pushinteger(l, frames);
    }
    return 2;
}

void audio_lua_register(lua_State *l) {
    lua_pushcfunction(l, lua_audio_input);
    lua_setfield(l, -2, "audio_input");
    lua_pushcfunction(l, lua_audio_now);
    lua_setfield(l, -2, "audio_now");
}

void audio_lua_stop(void) {
    if (router_up) {
        input_router_stop();
        router_up = false;
    }
}
