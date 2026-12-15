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

static bool counts_for(route_t r, const route_port_t *p) {
    if (!p->output || !p->audio) {
        return false;
    }
    switch (r) {
    case ROUTE_MIC:
        return p->physical && starts_with(p->name, "system:capture_");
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

int route_targets(route_t r, const route_port_t *ports, int n, int port) {
    if (port < 0 || port >= n) {
        return 0;
    }
    if (route_daw_plays(ports, n)) {
        const char *name = ports[port].name;
        return strcmp(name, DAW_LEFT) == 0 ? 1 : strcmp(name, DAW_RIGHT) == 0 ? 2 : 0;
    }
    if (!counts_for(r, &ports[port])) {
        return 0;
    }
    const char *name = ports[port].name;
    if (r == ROUTE_PLUG) {
        if (strcmp(name, "zyxdrasil-rack:out_1") == 0) {
            return 1;
        }
        return strcmp(name, "zyxdrasil-rack:out_2") == 0 ? 2 : 0;
    }
    // its place among the ones of its kind (MIC: all the captures; SYS: its program's)
    int place = 0, of = 0;
    for (int i = 0; i < n; i++) {
        if (!counts_for(r, &ports[i]) || (r == ROUTE_SYS && !same_client(ports[i].name, name))) {
            continue;
        }
        if (i < port) {
            place++;
        }
        of++;
    }
    if (r == ROUTE_MIC) {
        if (of == 1) {
            return 3; // a mono microphone into both
        }
        return place == 0 ? 1 : place == 1 ? 2 : 0;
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

