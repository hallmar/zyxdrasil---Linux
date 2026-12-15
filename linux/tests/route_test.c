// the INPUT switch's choice of ports (src/audio/route.c): for each mode, which ports go
// into crone:input_1 and _2. built and run by linux/tests/run.sh

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#include "route.h"

static int bad = 0;

static void expect(int ok, const char *what, ...) {
    if (ok) {
        return;
    }
    va_list args;
    va_start(args, what);
    printf("FAIL ");
    vprintf(what, args);
    printf("\n");
    va_end(args);
    bad++;
}

// a graph like PipeWire's, seen through JACK (outputs only: inputs never count)
static const route_port_t GRAPH[] = {
    {"system:capture_1", true, true, true},
    {"system:capture_2", true, true, true},
    {"system:monitor_FL", false, true, true},
    {"Zen:output_FL", false, true, true},
    {"Zen:output_FR", false, true, true},
    {"Zen:output_FL-52375", false, true, true},
    {"Zen:output_FR-52376", false, true, true},
    {"Rhythmbox:output_FL", false, true, true},
    {"Rhythmbox:output_FR", false, true, true},
    {"Mono Voice:output_MONO", false, true, true},
    {"Bose Mini II SoundLink:monitor_FL", false, true, true},
    {"Headset Mono:capture_MONO", true, true, true},
    {"crone:output_1", false, true, true},
    {"SuperCollider:out_1", false, true, true},
    {"softcut:output_1", false, true, true},
    {"zyxdrasil-rack:out_1", false, true, true},
    {"zyxdrasil-rack:out_2", false, true, true},
    {"Midi-Bridge:Midi Through:(capture_0) Midi Through Port-0", false, true, false},
    {"Synth:out_1", false, true, true},
    {"Synth:out_2", false, true, true},
    {"Synth:out_3", false, true, true},
    {"Pad:Out Left", false, true, true},
    {"Pad:Out Right", false, true, true},
};
#define N ((int)(sizeof GRAPH / sizeof GRAPH[0]))

static int targets(route_t r, const char *name) {
    for (int i = 0; i < N; i++) {
        if (strcmp(GRAPH[i].name, name) == 0) {
            return route_targets(r, GRAPH, N, i);
        }
    }
    printf("no port %s in the test graph\n", name);
    bad++;
    return -1;
}

static void is(route_t r, const char *name, int want) {
    int got = targets(r, name);
    expect(got == want, "%s: %s goes to %d, not %d", route_name(r), name, got, want);
}

int main(void) {
    // names
    for (int r = ROUTE_OFF; r <= ROUTE_PLUG; r++) {
        expect(route_find(route_name((route_t)r)) == r, "the name of mode %d", r);
    }
    expect(route_find("system") == -1 && route_find(NULL) == -1, "not a mode");

    // off: nothing at all
    for (int i = 0; i < N; i++) {
        expect(route_targets(ROUTE_OFF, GRAPH, N, i) == 0, "off: %s", GRAPH[i].name);
    }

    // mic: the default input, left and right; nothing else
    is(ROUTE_MIC, "system:capture_1", 1);
    is(ROUTE_MIC, "system:capture_2", 2);
    is(ROUTE_MIC, "Headset Mono:capture_MONO", 0);
    is(ROUTE_MIC, "Zen:output_FL", 0);
    is(ROUTE_MIC, "zyxdrasil-rack:out_1", 0);
    // a mono microphone: into both
    const route_port_t mono[] = {{"system:capture_1", true, true, true}, {"Zen:output_FL", false, true, true}};
    expect(route_targets(ROUTE_MIC, mono, 2, 0) == 3, "mic: a mono microphone into both");

    // sys: other programs, by side, each of their streams
    is(ROUTE_SYS, "Zen:output_FL", 1);
    is(ROUTE_SYS, "Zen:output_FR", 2);
    is(ROUTE_SYS, "Zen:output_FL-52375", 1);
    is(ROUTE_SYS, "Zen:output_FR-52376", 2);
    is(ROUTE_SYS, "Rhythmbox:output_FL", 1);
    is(ROUTE_SYS, "Rhythmbox:output_FR", 2);
    is(ROUTE_SYS, "Mono Voice:output_MONO", 3);
    is(ROUTE_SYS, "Pad:Out Left", 1);
    is(ROUTE_SYS, "Pad:Out Right", 2);
    is(ROUTE_SYS, "Synth:out_1", 1);
    is(ROUTE_SYS, "Synth:out_2", 2);
    is(ROUTE_SYS, "Synth:out_3", 1);
    // not the sound card, its monitors, norns' own programs or MIDI
    is(ROUTE_SYS, "system:capture_1", 0);
    is(ROUTE_SYS, "system:monitor_FL", 0);
    is(ROUTE_SYS, "Bose Mini II SoundLink:monitor_FL", 0);
    is(ROUTE_SYS, "Headset Mono:capture_MONO", 0);
    is(ROUTE_SYS, "crone:output_1", 0);
    is(ROUTE_SYS, "SuperCollider:out_1", 0);
    is(ROUTE_SYS, "softcut:output_1", 0);
    is(ROUTE_SYS, "zyxdrasil-rack:out_1", 0);
    is(ROUTE_SYS, "Midi-Bridge:Midi Through:(capture_0) Midi Through Port-0", 0);
    // a program with one output, whatever its name: heard on both sides
    const route_port_t one[] = {{"Player:output_FL", false, true, true}};
    expect(route_targets(ROUTE_SYS, one, 1, 0) == 3, "sys: one output into both");

    // plug: the plugin host's two outputs, nothing else
    is(ROUTE_PLUG, "zyxdrasil-rack:out_1", 1);
    is(ROUTE_PLUG, "zyxdrasil-rack:out_2", 2);
    is(ROUTE_PLUG, "Zen:output_FL", 0);
    is(ROUTE_PLUG, "system:capture_1", 0);

    // an input port never counts
    const route_port_t in[] = {{"Zen:input_FL", false, false, true}};
    expect(route_targets(ROUTE_SYS, in, 1, 0) == 0, "an input port");

    if (bad == 0) {
        printf("route: ok\n");
    }
    // a DAW plays (the DAW bridge's ports are there): norns hears the DAW, in every mode
    {
        static route_port_t with_daw[N + 4];
        memcpy(with_daw, GRAPH, sizeof GRAPH);
        with_daw[N] = (route_port_t){"zyxdrasil-daw:out_1", false, true, true};
        with_daw[N + 1] = (route_port_t){"zyxdrasil-daw:out_2", false, true, true};
        with_daw[N + 2] = (route_port_t){"zyxdrasil-daw:in_1", false, false, true};
        with_daw[N + 3] = (route_port_t){"zyxdrasil-daw:in_2", false, false, true};
        expect(route_daw_plays(with_daw, N + 4), "the DAW's ports: a DAW plays");
        expect(!route_daw_plays(GRAPH, N), "no DAW's ports: none plays");
        for (int r = ROUTE_OFF; r <= ROUTE_PLUG; r++) {
            for (int i = 0; i < N + 4; i++) {
                int got = route_targets((route_t)r, with_daw, N + 4, i);
                int want = i == N ? 1 : i == N + 1 ? 2 : 0;
                expect(got == want, "a DAW plays, %s: %s goes to %d, not %d", route_name((route_t)r), with_daw[i].name,
                       got, want);
            }
        }
        // and SYS never takes the DAW's sound for another program's
        expect(route_targets(ROUTE_SYS, with_daw, N, N - 1) == targets(ROUTE_SYS, "Pad:Out Right"),
               "SYS without the DAW's ports as before");
    }

    return bad == 0 ? 0 : 1;
}
