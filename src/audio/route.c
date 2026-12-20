// The INPUT switch's choice of ports: see route.h.

#include "route.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

//// names

static const char *const NAMES[] = {"off", "mic", "sys", "plug"};

const char *route_name(route_t r) {
    return r >= ROUTE_OFF && r <= ROUTE_PLUG ? NAMES[r] : "off";
}

int route_find(const char *name) {
    for (int i = 0; name != NULL && i < 4; i++) {
        if (strcmp(name, NAMES[i]) == 0) {
            return i;
        }
    }
    return -1;
}

//// the choice of ports

// the client's part of "client:port", into buf
static void client_of(const char *port, char *buf, size_t size) {
    const char *colon = strchr(port, ':');
    size_t n = colon != NULL ? (size_t)(colon - port) : strlen(port);
    if (n >= size) {
        n = size - 1;
    }
    memcpy(buf, port, n);
    buf[n] = '\0';
}

static bool same_client(const char *a, const char *b) {
    char ca[256], cb[256];
    client_of(a, ca, sizeof ca);
    client_of(b, cb, sizeof cb);
    return strcmp(ca, cb) == 0;
}

static bool starts_with(const char *s, const char *prefix) {
    return strncmp(s, prefix, strlen(prefix)) == 0;
}

static bool contains_nocase(const char *s, const char *word) {
    size_t n = strlen(word);
    for (; *s; s++) {
        if (strncasecmp(s, word, n) == 0) {
            return true;
        }
    }
    return false;
}

// norns' own programs and the sound card: never part of "every other program"
static bool not_another_program(const char *port) {
    char c[256];
    client_of(port, c, sizeof c);
    return strcmp(c, "system") == 0 || strcmp(c, "crone") == 0 || strcmp(c, "softcut") == 0 ||
           strcmp(c, "SuperCollider") == 0 || strncasecmp(c, "zyxdrasil", 9) == 0 || strstr(port, ":monitor_") != NULL;
}

// the side a program's output plays on, from its name: 1 left, 2 right, 3 both, 0 unknown
static int side_from_name(const char *port) {
    const char *colon = strchr(port, ':');
    char t[256];
    snprintf(t, sizeof t, "%s", colon != NULL ? colon + 1 : port);
    // PipeWire numbers a program's second stream: output_FL-52375
    size_t n = strlen(t);
    size_t d = n;
    while (d > 0 && isdigit((unsigned char)t[d - 1])) {
        d--;
    }
    if (d < n && d > 0 && t[d - 1] == '-') {
        t[d - 1] = '\0';
        n = d - 1;
    }
    if (contains_nocase(t, "left")) {
        return 1;
    }
    if (contains_nocase(t, "right")) {
        return 2;
    }
    if (contains_nocase(t, "mono") || (n >= 2 && strcmp(t + n - 2, "FC") == 0)) {
        return 3;
    }
    if (n >= 1 && (t[n - 1] == 'L' || t[n - 1] == 'R')) {
        // FL, RL, SL, _L, -L, .L, or the name is just L / R
        char before = n >= 2 ? t[n - 2] : '_';
        if (strchr("FRS_-. ", before) != NULL || n == 1) {
            return t[n - 1] == 'L' ? 1 : 2;
        }
    }
    if (n >= 1 && isdigit((unsigned char)t[n - 1])) {
        size_t k = n;
        while (k > 0 && isdigit((unsigned char)t[k - 1])) {
            k--;
        }
        return atoi(t + k) % 2 == 1 ? 1 : 2;
    }
    return 0;
}

// an input device's input: a sound card's port that records (not a MIDI one)
static bool is_capture(const route_port_t *p) {
    return p->output && p->audio && p->physical && strstr(p->name, ":capture_") != NULL;
}

// the client of the ports MIC takes: "system" for the default input, whether it is asked
// for as the default or by its own name
static const char *mic_client(const route_mic_t *mic) {
    if (mic == NULL || mic->device == NULL || mic->device[0] == '\0') {
        return "system";
    }
    if (mic->default_name != NULL && strcmp(mic->device, mic->default_name) == 0) {
        return "system";
    }
    return mic->device;
}

static bool of_client(const char *port, const char *client) {
    size_t n = strlen(client);
    return strncmp(port, client, n) == 0 && port[n] == ':';
}

static bool counts_for(route_t r, const route_mic_t *mic, const route_port_t *p) {
    if (!p->output || !p->audio) {
        return false;
    }
    switch (r) {
    case ROUTE_MIC:
        return is_capture(p) && of_client(p->name, mic_client(mic));
    case ROUTE_SYS:
        return !p->physical && !not_another_program(p->name);
    case ROUTE_PLUG:
        return starts_with(p->name, "zyxdrasil-rack:out_");
    default:
        return false;
    }
}

// the DAW bridge's ports with the DAW's sound
#define DAW_LEFT "zyxdrasil-daw:out_1"
#define DAW_RIGHT "zyxdrasil-daw:out_2"

bool route_daw_plays(const route_port_t *ports, int n) {
    for (int i = 0; i < n; i++) {
        if (ports[i].output && ports[i].audio && strcmp(ports[i].name, DAW_LEFT) == 0) {
            return true;
        }
    }
    return false;
}

int route_targets(route_t r, const route_mic_t *mic, const route_port_t *ports, int n, int port) {
    if (port < 0 || port >= n) {
        return 0;
    }
    if (route_daw_plays(ports, n)) {
        const char *name = ports[port].name;
        return strcmp(name, DAW_LEFT) == 0 ? 1 : strcmp(name, DAW_RIGHT) == 0 ? 2 : 0;
    }
    if (!counts_for(r, mic, &ports[port])) {
        return 0;
    }
    const char *name = ports[port].name;
    if (r == ROUTE_PLUG) {
        if (strcmp(name, "zyxdrasil-rack:out_1") == 0) {
            return 1;
        }
        return strcmp(name, "zyxdrasil-rack:out_2") == 0 ? 2 : 0;
    }
    // its place among the ones of its kind (MIC: the device's inputs; SYS: its program's)
    int place = 0, of = 0;
    for (int i = 0; i < n; i++) {
        if (!counts_for(r, mic, &ports[i]) || (r == ROUTE_SYS && !same_client(ports[i].name, name))) {
            continue;
        }
        if (i < port) {
            place++;
        }
        of++;
    }
    if (r == ROUTE_MIC) {
        // the pair's first input left, its second right; a pair with only its first (a mono
        // microphone, the last of an odd number) into both
        int first = mic != NULL && mic->pair > 0 ? 2 * mic->pair : 0;
        if (place == first) {
            return of == first + 1 ? 3 : 1;
        }
        return place == first + 1 ? 2 : 0;
    }
    int side = side_from_name(name);
    if (of == 1 && side != 2) {
        return 3; // a program that plays in mono, heard on both sides
    }
    if (side != 0) {
        return side;
    }
    return place % 2 == 0 ? 1 : 2;
}


//// the input devices

int route_devices(const route_port_t *ports, int n, const char *default_name, route_device_t *out, int max) {
    int count = 0;
    // the default input first: its ports are system's
    for (int i = 0; i < n; i++) {
        if (!is_capture(&ports[i]) || !of_client(ports[i].name, "system")) {
            continue;
        }
        if (count == 0 && max > 0) {
            snprintf(out[0].name, sizeof out[0].name, "%s", default_name != NULL ? default_name : "");
            out[0].inputs = 0;
            out[0].is_default = true;
            count = 1;
        }
        out[0].inputs++;
    }
    for (int i = 0; i < n; i++) {
        if (!is_capture(&ports[i]) || of_client(ports[i].name, "system")) {
            continue;
        }
        char client[ROUTE_DEVICE_NAME];
        client_of(ports[i].name, client, sizeof client);
        int k = 0;
        while (k < count && (out[k].is_default || strcmp(out[k].name, client) != 0)) {
            k++;
        }
        if (k == count) {
            if (count >= max) {
                continue;
            }
            snprintf(out[k].name, sizeof out[k].name, "%s", client);
            out[k].inputs = 0;
            out[k].is_default = false;
            count++;
        }
        out[k].inputs++;
    }
    return count;
}
