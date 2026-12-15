// The INPUT switch's modes, and which ports each one plugs into norns' input: the choice
// of src/audio/input_router.h, apart from JACK (the tests use it as it is).

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    ROUTE_OFF,
    ROUTE_MIC,
    ROUTE_SYS,
    ROUTE_PLUG,
} route_t;

// the names, as Lua and the files use them: "off", "mic", "sys", "plug"
const char *route_name(route_t r);
// -1 for a name that isn't one
int route_find(const char *name);

// a port of the graph, as the router sees it
typedef struct {
    const char *name;   // "client:port"
    bool physical;      // a sound card's
    bool output;        // it plays (else it listens)
    bool audio;         // audio, not MIDI
} route_port_t;

// which of crone's inputs `port` goes into in mode r: bit 0 input_1, bit 1 input_2; 0 for
// none. `ports` is the whole graph (n of them), for the ports beside it. While a DAW plays
// Zyxdrasil, norns hears the DAW, whatever the mode
int route_targets(route_t r, const route_port_t *ports, int n, int port);

// a DAW plays Zyxdrasil: the DAW bridge's ports are there (src/bridge/daw_bridge.c, which
// has them only then)
bool route_daw_plays(const route_port_t *ports, int n);

#ifdef __cplusplus
}
#endif
