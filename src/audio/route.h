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

// what MIC hears (SYSTEM > AUDIO): an input device, and two of its inputs.
//
// A device's ports are named after it, as PipeWire describes it ("Digitone:capture_FL"),
// all but the desktop's default input's: norns sees that one as system:capture_N
// (jack.default-as-system, linux/zyxdrasil.sh), so its own name isn't in the graph and
// comes from elsewhere (default_name)
typedef struct {
    const char *device;       // its name, the client of its ports; NULL or "" the default input
    int pair;                 // 0 its inputs 1 and 2, 1 inputs 3 and 4, ...
    const char *default_name; // the default input's own name; NULL not known
} route_mic_t;

// which of crone's inputs `port` goes into in mode r: bit 0 input_1, bit 1 input_2; 0 for
// none. `ports` is the whole graph (n of them), for the ports beside it. mic: MIC's device
// (NULL the default input's first two). While a DAW plays Zyxdrasil, norns hears the DAW,
// whatever the mode
int route_targets(route_t r, const route_mic_t *mic, const route_port_t *ports, int n, int port);

// an input device in the graph
#define ROUTE_DEVICE_NAME 256
typedef struct {
    char name[ROUTE_DEVICE_NAME]; // "" the default input, its own name not known
    int inputs;                   // how many
    bool is_default;              // the desktop's default input
} route_device_t;

// the input devices in the graph: the default input first (when there is one), then the
// others in the graph's order, at most max of them; how many there are
int route_devices(const route_port_t *ports, int n, const char *default_name, route_device_t *out, int max);

// a DAW plays Zyxdrasil: the DAW bridge's ports are there (src/bridge/daw_bridge.c, which
// has them only then)
bool route_daw_plays(const route_port_t *ports, int n);

#ifdef __cplusplus
}
#endif
