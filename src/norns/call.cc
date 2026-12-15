// Calls into norns' Lua: see call.h.

#include "call.h"

#include <stdio.h>

#include <string>
#include <vector>

#include <lauxlib.h>
#include <lua.h>

#include "event_custom.h"
#include "events.h"

namespace {

// one call on its way: the function's name, then its arguments
struct pending_call {
    std::vector<std::string> words;
};

void call_weave(lua_State *l, void *value, void *context) {
    (void)context;
    const std::vector<std::string> &w = static_cast<pending_call *>(value)->words;
    int top = lua_gettop(l);
    if (lua_getglobal(l, "_norns") == LUA_TTABLE && lua_getfield(l, -1, w[0].c_str()) == LUA_TFUNCTION) {
        int n = (int)w.size() - 1;
        luaL_checkstack(l, n, "lua call");
        for (int i = 1; i <= n; i++) {
            lua_pushlstring(l, w[i].data(), w[i].size());
        }
        int status = lua_pcall(l, n, 0, 0);
        if (status != LUA_OK) {
            fprintf(stderr, "_norns.%s: %s\n", w[0].c_str(), lua_tostring(l, -1));
        }
    }
    lua_settop(l, top);
}

void call_free(void *value, void *context) {
    (void)context;
    delete static_cast<pending_call *>(value);
}

struct event_custom_ops call_ops = {
    .type_name = "lua call",
    .weave = call_weave,
    .free = call_free,
};

} // namespace

void norns_call(const char *name, int n, const char *const *args) {
    auto *c = new pending_call;
    c->words.emplace_back(name);
    for (int i = 0; i < n; i++) {
        c->words.emplace_back(args[i] != nullptr ? args[i] : "");
    }
    event_post(event_custom_new(&call_ops, c, nullptr));
}
