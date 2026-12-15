/*
 * rack_link.h: norns' side of the plugin host (rack_link.cc)
 */

#pragma once

#include <stdbool.h>

#include <lua.h>

#ifdef __cplusplus
extern "C" {
#endif

// the thread that talks to the host; at the start (more calls do nothing)
void rack_link_start(void);
// _norns.plugin_cmd, into the table on top of the stack (_norns), on Lua's thread
void rack_link_register(lua_State *l);
// one message (rack_proto.h); false while the host is not there
bool rack_link_send(const char *msg);

#ifdef __cplusplus
}
#endif
