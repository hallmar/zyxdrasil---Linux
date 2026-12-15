// Calls into norns' Lua from any thread: _norns.<name>(arguments, all strings), run later
// on Lua's own thread through norns' event queue. Nothing happens when _norns.<name> isn't
// a function (yet).

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

void norns_call(const char *name, int n, const char *const *args);

#ifdef __cplusplus
}
#endif
