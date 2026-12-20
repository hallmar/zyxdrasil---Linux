// The INPUT switch for Lua (lua/core/zyxdrasil_audio.lua):
//   _norns.audio_input(mode)   "off", "mic", "sys" or "plug": what norns' input hears
//                              (input_router.h); the mode it is now
//   _norns.audio_now()         rate, buffer: what PipeWire runs norns at now (nil, nil
//                              before the first audio_input)
//   _norns.audio_device(name, pair)  MIC's device ("" the default input) and its pair (0
//                              inputs 1-2, 1 inputs 3-4, ...); before the first audio_input too
//   _norns.audio_devices()     the input devices there are now: {{name, inputs, default}, ...},
//                              the default input first; nil before the first audio_input

#pragma once

#include <lua.h>

#ifdef __cplusplus
extern "C" {
#endif

// into the table on top of the stack (_norns), on Lua's thread
void audio_lua_register(lua_State *l);
// at norns' end
void audio_lua_stop(void);

#ifdef __cplusplus
}
#endif
