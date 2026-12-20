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
            return route_targets(r, NULL, GRAPH, N, i);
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
        expect(route_targets(ROUTE_OFF, NULL, GRAPH, N, i) == 0, "off: %s", GRAPH[i].name);
    }

    // mic: the default input, left and right; nothing else
    is(ROUTE_MIC, "system:capture_1", 1);
    is(ROUTE_MIC, "system:capture_2", 2);
    is(ROUTE_MIC, "Headset Mono:capture_MONO", 0);
    is(ROUTE_MIC, "Zen:output_FL", 0);
    is(ROUTE_MIC, "zyxdrasil-rack:out_1", 0);
    // a mono microphone: into both
    const route_port_t mono[] = {{"system:capture_1", true, true, true}, {"Zen:output_FL", false, true, true}};
    expect(route_targets(ROUTE_MIC, NULL, mono, 2, 0) == 3, "mic: a mono microphone into both");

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
    expect(route_targets(ROUTE_SYS, NULL, one, 1, 0) == 3, "sys: one output into both");

    // plug: the plugin host's two outputs, nothing else
    is(ROUTE_PLUG, "zyxdrasil-rack:out_1", 1);
    is(ROUTE_PLUG, "zyxdrasil-rack:out_2", 2);
    is(ROUTE_PLUG, "Zen:output_FL", 0);
    is(ROUTE_PLUG, "system:capture_1", 0);

    // an input port never counts
    const route_port_t in[] = {{"Zen:input_FL", false, false, true}};
    expect(route_targets(ROUTE_SYS, NULL, in, 1, 0) == 0, "an input port");

    // mic on a device of its own (SYSTEM > AUDIO), by the name PipeWire gives it
    {
        const route_port_t g[] = {
            {"system:capture_1", true, true, true},
            {"system:capture_2", true, true, true},
            {"Digitone:capture_FL", true, true, true},
            {"Digitone:capture_FR", true, true, true},
            {"Interface 8:capture_AUX0", true, true, true},
            {"Interface 8:capture_AUX1", true, true, true},
            {"Interface 8:capture_AUX2", true, true, true},
            {"Interface 8:capture_AUX3", true, true, true},
            {"Interface 8:capture_AUX4", true, true, true},
            {"Interface 8:monitor_AUX0", false, true, true},
            {"Digitone Midi:capture_0", true, true, false},
            {"Digitone 2:capture_FL", true, true, true},
            {"Zen:output_FL", false, true, true},
        };
        int gn = (int)(sizeof g / sizeof g[0]);
        // the targets of every port, as "port:targets ..." for the ones that go somewhere
        #define ALL(mic, want)                                                                           \
            do {                                                                                         \
                char got[512] = "";                                                                      \
                for (int i = 0; i < gn; i++) {                                                           \
                    int t = route_targets(ROUTE_MIC, mic, g, gn, i);                                     \
                    if (t != 0) {                                                                        \
                        snprintf(got + strlen(got), sizeof got - strlen(got), "%s%s:%d", got[0] ? " " : "", \
                                 g[i].name, t);                                                          \
                    }                                                                                    \
                }                                                                                        \
                expect(strcmp(got, want) == 0, "mic %s: %s, not %s", #mic, got, want);                   \
            } while (0)
        route_mic_t deflt = {"", 0, NULL};
        route_mic_t digitone = {"Digitone", 0, NULL};
        route_mic_t digitone_34 = {"Digitone", 1, NULL};
        route_mic_t eight_12 = {"Interface 8", 0, NULL};
        route_mic_t eight_34 = {"Interface 8", 1, NULL};
        route_mic_t eight_5 = {"Interface 8", 2, NULL};
        route_mic_t mono = {"Digitone 2", 0, NULL};
        route_mic_t gone = {"Model Cycles", 0, NULL};
        route_mic_t is_default = {"Headset", 0, "Headset"};
        route_mic_t not_default = {"Digitone", 0, "Headset"};
        ALL(NULL, "system:capture_1:1 system:capture_2:2");
        ALL(&deflt, "system:capture_1:1 system:capture_2:2");
        ALL(&digitone, "Digitone:capture_FL:1 Digitone:capture_FR:2");
        ALL(&digitone_34, ""); // it has no inputs 3 and 4: silent
        ALL(&eight_12, "Interface 8:capture_AUX0:1 Interface 8:capture_AUX1:2");
        ALL(&eight_34, "Interface 8:capture_AUX2:1 Interface 8:capture_AUX3:2");
        ALL(&eight_5, "Interface 8:capture_AUX4:3"); // the last of five: into both
        ALL(&mono, "Digitone 2:capture_FL:3");       // not "Digitone"'s
        ALL(&gone, "");                              // unplugged: silent until it is back
        ALL(&is_default, "system:capture_1:1 system:capture_2:2");
        ALL(&not_default, "Digitone:capture_FL:1 Digitone:capture_FR:2");
        #undef ALL

        // the devices: the default first, then the others; not monitors, MIDI or programs
        route_device_t d[8];
        int nd = route_devices(g, gn, "Headset", d, 8);
        expect(nd == 4, "devices: %d, not 4", nd);
        expect(nd >= 1 && d[0].is_default && strcmp(d[0].name, "Headset") == 0 && d[0].inputs == 2, "devices: default");
        expect(nd >= 2 && !d[1].is_default && strcmp(d[1].name, "Digitone") == 0 && d[1].inputs == 2, "devices: Digitone");
        expect(nd >= 3 && strcmp(d[2].name, "Interface 8") == 0 && d[2].inputs == 5, "devices: Interface 8 has %d",
               nd >= 3 ? d[2].inputs : -1);
        expect(nd >= 4 && strcmp(d[3].name, "Digitone 2") == 0 && d[3].inputs == 1, "devices: Digitone 2");
        nd = route_devices(g, gn, NULL, d, 8);
        expect(nd == 4 && d[0].is_default && d[0].name[0] == '\0', "devices: the default's name not known");
        nd = route_devices(g, gn, NULL, d, 2);
        expect(nd == 2, "devices: at most max");
        nd = route_devices(g + 2, gn - 2, NULL, d, 8);
        expect(nd == 3 && !d[0].is_default, "devices: no default input");
    }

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
                int got = route_targets((route_t)r, NULL, with_daw, N + 4, i);
                int want = i == N ? 1 : i == N + 1 ? 2 : 0;
                expect(got == want, "a DAW plays, %s: %s goes to %d, not %d", route_name((route_t)r), with_daw[i].name,
                       got, want);
            }
        }
        // and SYS never takes the DAW's sound for another program's
        expect(route_targets(ROUTE_SYS, NULL, with_daw, N, N - 1) == targets(ROUTE_SYS, "Pad:Out Right"),
               "SYS without the DAW's ports as before");
    }

    return bad == 0 ? 0 : 1;
}
