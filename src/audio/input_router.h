// What norns' input hears: the INPUT switch in Zyxdrasil's window. A JACK client of its own
// ("zyxdrasil-input") owns everything plugged into crone:input_1 and crone:input_2 and
// keeps it as the mode says, while programs and ports come and go:
//
//   ROUTE_MIC    the desktop's default input (system:capture_*): the first two, or a mono
//                one into both
//   ROUTE_SYS    every other program's sound (a browser, a synth): each of their outputs,
//                left into input_1 and right into input_2. Not norns' own clients, not
//                the sound card, not a sink's monitor
//   ROUTE_PLUG   the plugin host (zyxdrasil-rack:out_1 and out_2), when it is there
//   ROUTE_OFF    nothing
//
// Anything else plugged into crone's inputs (norns plugs the default input in when it
// starts) is taken out.
//
// While a DAW plays Zyxdrasil (the DAW bridge's ports are there, src/bridge/daw_bridge.c)
// norns' input hears the DAW instead, and norns' outputs play into the DAW instead of what
// they played into (the speakers); that comes back when the DAW stops.

#pragma once

#include <stdbool.h>

#include "route.h"

#ifdef __cplusplus
extern "C" {
#endif

// starts the client and its thread, in mode `r`; 0 when it runs, -1 without JACK
int input_router_start(route_t r);
// from any thread
void input_router_set(route_t r);
route_t input_router_mode(void);
void input_router_stop(void);
// what the sound runs at, as the client sees it from inside the graph: false without JACK
bool input_router_now(int *rate, int *frames);

// from any thread: how much of each audio cycle the whole graph takes (0-100, PipeWire's
// DSP load: every program playing, not only norns), and the dropouts (cycles it didn't
// finish in time, as JACK's xruns) since the client started. false without JACK
bool input_router_load(float *load, unsigned *dropouts);

#ifdef __cplusplus
}
#endif
