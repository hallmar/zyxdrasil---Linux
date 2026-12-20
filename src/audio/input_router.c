// What norns' input hears: see input_router.h.

#ifndef _GNU_SOURCE
#define _GNU_SOURCE // pipe2
#endif
#include "input_router.h"

#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <jack/jack.h>

#define CLIENT_NAME "zyxdrasil-input"
#define MAX_PORTS 512
#define MAX_LINKS 64

// after a change in the graph, a moment for the rest of it to come (a program opens its
// left and right port one after the other) before the inputs are put right
#define SETTLE_MS 60

static const char *const CRONE_IN[2] = {"crone:input_1", "crone:input_2"};
static const char *const CRONE_OUT[2] = {"crone:output_1", "crone:output_2"};
static const char *const DAW_IN[2] = {"zyxdrasil-daw:in_1", "zyxdrasil-daw:in_2"};

//// the client

static struct {
    jack_client_t *client;
    pthread_t thread;
    pthread_mutex_t lock;
    pthread_cond_t cond;
    bool changed; // the graph or the mode changed: put the inputs right
    bool stop;
    bool gone;    // JACK went away
    atomic_int mode;
    atomic_uint dropouts; // JACK's xruns, since the client started
    // MIC's device and pair (under lock): "" the default input
    char device[ROUTE_DEVICE_NAME];
    int pair;
} r = {.lock = PTHREAD_MUTEX_INITIALIZER, .cond = PTHREAD_COND_INITIALIZER};

//// the default input's own name

extern char **environ;

// the default input's name as PipeWire describes it (node.description), which norns' JACK
// client doesn't see (it sees system:capture_N): from WirePlumber, `wpctl inspect
// @DEFAULT_AUDIO_SOURCE@`. started directly, no shell, its output read for at most a
// second. false when it can't say (no wpctl, no default input)
static bool ask_default_name(char *name, size_t size) {
    int out[2];
    if (pipe2(out, O_CLOEXEC) != 0) {
        return false;
    }
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, out[1], STDOUT_FILENO);
    posix_spawn_file_actions_addopen(&fa, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    char *argv[] = {(char *)"wpctl", (char *)"inspect", (char *)"@DEFAULT_AUDIO_SOURCE@", NULL};
    pid_t pid;
    int failed = posix_spawnp(&pid, "wpctl", &fa, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&fa);
    close(out[1]);
    if (failed != 0) {
        close(out[0]);
        return false;
    }
    char text[16384];
    size_t len = 0;
    struct timespec start;
    clock_gettime(CLOCK_MONOTONIC, &start);
    for (;;) {
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        long left = 1000 - ((now.tv_sec - start.tv_sec) * 1000 + (now.tv_nsec - start.tv_nsec) / 1000000);
        struct pollfd pf = {.fd = out[0], .events = POLLIN};
        if (left <= 0 || poll(&pf, 1, (int)left) <= 0) {
            kill(pid, SIGKILL);
            break;
        }
        ssize_t got = read(out[0], text + len, sizeof text - 1 - len);
        if (got <= 0) {
            break;
        }
        len += (size_t)got;
        if (len == sizeof text - 1) {
            break;
        }
    }
    close(out[0]);
    waitpid(pid, NULL, 0);
    text[len] = '\0';
    // a line `  * node.description = "CORSAIR HS70 Pro Wireless Gaming Headset Mono"`
    const char *key = "node.description = \"";
    const char *at = strstr(text, key);
    if (at == NULL) {
        return false;
    }
    at += strlen(key);
    const char *end = strchr(at, '\n');
    end = end != NULL ? end : at + strlen(at);
    while (end > at && end[-1] != '"') {
        end--;
    }
    if (end <= at) {
        return false;
    }
    size_t n = (size_t)(end - 1 - at);
    if (n >= size) {
        n = size - 1;
    }
    memcpy(name, at, n);
    name[n] = '\0';
    return n > 0;
}

//// the graph

// the graph's outputs as route.h wants them, into ports (max of them); the names stay the
// caller's to free (jack_free) in *names
static int read_graph(jack_client_t *c, const char ***names, route_port_t *ports, int max) {
    *names = jack_get_ports(c, NULL, NULL, JackPortIsOutput);
    int n = 0;
    for (; *names != NULL && (*names)[n] != NULL && n < max; n++) {
        jack_port_t *p = jack_port_by_name(c, (*names)[n]);
        const char *type = p != NULL ? jack_port_type(p) : "";
        int flags = p != NULL ? jack_port_flags(p) : 0;
        ports[n] = (route_port_t){
            .name = (*names)[n],
            .physical = (flags & JackPortIsPhysical) != 0,
            .output = true,
            .audio = type != NULL && strcmp(type, JACK_DEFAULT_AUDIO_TYPE) == 0,
        };
    }
    return n;
}

// the graph has a device's inputs, by its name
static bool has_device(const route_port_t *ports, int n, const char *device) {
    route_device_t d[64];
    int nd = route_devices(ports, n, NULL, d, 64);
    for (int i = 0; i < nd; i++) {
        if (!d[i].is_default && strcmp(d[i].name, device) == 0) {
            return true;
        }
    }
    return false;
}

static void poke(void) {
    pthread_mutex_lock(&r.lock);
    r.changed = true;
    pthread_cond_signal(&r.cond);
    pthread_mutex_unlock(&r.lock);
}

// JACK's callbacks may not change the graph themselves: they only wake the thread
static void on_port(jack_port_id_t id, int registered, void *arg) {
    (void)id;
    (void)registered;
    (void)arg;
    poke();
}

static void on_connect(jack_port_id_t a, jack_port_id_t b, int connected, void *arg) {
    (void)a;
    (void)b;
    (void)connected;
    (void)arg;
    poke();
}

// a cycle the graph didn't finish in time: something that plays into the sound card was
// late (a dropout). JACK's own thread; only counts
static int on_xrun(void *arg) {
    (void)arg;
    atomic_fetch_add(&r.dropouts, 1);
    return 0;
}

static void jack_gone(void *arg) {
    (void)arg;
    pthread_mutex_lock(&r.lock);
    r.gone = true;
    pthread_cond_signal(&r.cond);
    pthread_mutex_unlock(&r.lock);
}

typedef struct {
    char from[320];
    int to; // 0 or 1: crone:input_1 or _2
} link_t;

static bool has_link(const link_t *links, int n, const char *from, int to) {
    for (int i = 0; i < n; i++) {
        if (links[i].to == to && strcmp(links[i].from, from) == 0) {
            return true;
        }
    }
    return false;
}

// what norns' outputs played into before a DAW took them (`from`: the port they played
// into, `to`: which output), given back when the DAW stops
static link_t set_aside[MAX_LINKS];
static int nset_aside;

static void set_aside_once(const char *port, int output) {
    for (int i = 0; i < nset_aside; i++) {
        if (set_aside[i].to == output && strcmp(set_aside[i].from, port) == 0) {
            return;
        }
    }
    if (nset_aside < MAX_LINKS) {
        snprintf(set_aside[nset_aside].from, sizeof set_aside[nset_aside].from, "%s", port);
        set_aside[nset_aside].to = output;
        nset_aside++;
    }
}

// crone's outputs: into the DAW while one plays, else as they were
static void outputs_right(jack_client_t *c, bool daw) {
    if (!daw) {
        for (int i = 0; i < nset_aside; i++) {
            jack_connect(c, CRONE_OUT[set_aside[i].to], set_aside[i].from);
        }
        nset_aside = 0;
        return;
    }
    for (int k = 0; k < 2; k++) {
        jack_port_t *out = jack_port_by_name(c, CRONE_OUT[k]);
        if (out == NULL) {
            continue;
        }
        bool into_daw = false;
        const char **to = jack_port_get_all_connections(c, out);
        for (int i = 0; to != NULL && to[i] != NULL; i++) {
            if (strcmp(to[i], DAW_IN[k]) == 0) {
                into_daw = true;
            } else {
                set_aside_once(to[i], k);
                jack_disconnect(c, CRONE_OUT[k], to[i]);
            }
        }
        if (to != NULL) {
            jack_free(to);
        }
        if (!into_daw) {
            jack_connect(c, CRONE_OUT[k], DAW_IN[k]);
        }
    }
}

// crone's inputs as the mode wants them (and its outputs while a DAW plays)
static void put_right(route_t mode) {
    jack_client_t *c = r.client;
    if (jack_port_by_name(c, CRONE_IN[0]) == NULL) {
        return; // norns' audio isn't up yet: its ports come later, and wake the thread
    }
    char device[ROUTE_DEVICE_NAME];
    pthread_mutex_lock(&r.lock);
    snprintf(device, sizeof device, "%s", r.device);
    route_mic_t mic = {device, r.pair, NULL};
    pthread_mutex_unlock(&r.lock);

    // what should be plugged in
    static link_t want[MAX_LINKS];
    int nwant = 0;
    bool daw = false;
    const char **names = NULL;
    static route_port_t ports[MAX_PORTS];
    int n = read_graph(c, &names, ports, MAX_PORTS);
    if (names != NULL) {
        // MIC's device not in the graph by its name: it may be the default input, which norns
        // sees as system's. only then does its name need asking for
        char default_name[ROUTE_DEVICE_NAME];
        if (mode == ROUTE_MIC && device[0] != '\0' && !has_device(ports, n, device) &&
            ask_default_name(default_name, sizeof default_name)) {
            mic.default_name = default_name;
        }
        daw = route_daw_plays(ports, n);
        for (int i = 0; i < n; i++) {
            int to = route_targets(mode, &mic, ports, n, i);
            for (int k = 0; k < 2; k++) {
                if ((to & (1 << k)) != 0 && nwant < MAX_LINKS) {
                    snprintf(want[nwant].from, sizeof want[nwant].from, "%s", names[i]);
                    want[nwant].to = k;
                    nwant++;
                }
            }
        }
        jack_free(names);
    }

    // what is: out with what shouldn't be there
    static link_t have[MAX_LINKS];
    int nhave = 0;
    for (int k = 0; k < 2; k++) {
        jack_port_t *in = jack_port_by_name(c, CRONE_IN[k]);
        const char **from = in != NULL ? jack_port_get_all_connections(c, in) : NULL;
        for (int i = 0; from != NULL && from[i] != NULL; i++) {
            if (!has_link(want, nwant, from[i], k)) {
                jack_disconnect(c, from[i], CRONE_IN[k]);
            } else if (nhave < MAX_LINKS) {
                snprintf(have[nhave].from, sizeof have[nhave].from, "%s", from[i]);
                have[nhave].to = k;
                nhave++;
            }
        }
        if (from != NULL) {
            jack_free(from);
        }
    }

    // and in with what is missing
    for (int i = 0; i < nwant; i++) {
        if (!has_link(have, nhave, want[i].from, want[i].to)) {
            jack_connect(c, want[i].from, CRONE_IN[want[i].to]);
        }
    }
    outputs_right(c, daw);
}

// ms from now, as pthread_cond_timedwait counts (the realtime clock)
static struct timespec deadline(long ms) {
    struct timespec when;
    clock_gettime(CLOCK_REALTIME, &when);
    long ns = when.tv_nsec + ms * 1000000L;
    when.tv_sec += ns / 1000000000L;
    when.tv_nsec = ns % 1000000000L;
    return when;
}

static void *router_main(void *arg) {
    (void)arg;
    pthread_mutex_lock(&r.lock);
    while (!r.stop && !r.gone) {
        if (!r.changed) {
            pthread_cond_wait(&r.cond, &r.lock);
            continue;
        }
        // let the graph settle, then work from how it is then
        struct timespec settled = deadline(SETTLE_MS);
        while (!r.stop && !r.gone && pthread_cond_timedwait(&r.cond, &r.lock, &settled) == 0) {
        }
        r.changed = false;
        pthread_mutex_unlock(&r.lock);
        put_right((route_t)atomic_load(&r.mode));
        pthread_mutex_lock(&r.lock);
    }
    pthread_mutex_unlock(&r.lock);
    return NULL;
}

int input_router_start(route_t mode) {
    if (r.client != NULL) {
        input_router_set(mode);
        return 0;
    }
    atomic_store(&r.mode, mode);
    r.client = jack_client_open(CLIENT_NAME, JackNoStartServer, NULL);
    if (r.client == NULL) {
        fprintf(stderr, "input: no JACK, the INPUT switch does nothing\n");
        return -1;
    }
    jack_set_port_registration_callback(r.client, on_port, NULL);
    jack_set_port_connect_callback(r.client, on_connect, NULL);
    jack_on_shutdown(r.client, jack_gone, NULL);
    jack_set_xrun_callback(r.client, on_xrun, NULL);
    if (jack_activate(r.client) != 0) {
        jack_client_close(r.client);
        r.client = NULL;
        return -1;
    }
    r.stop = r.gone = false;
    r.changed = true;
    if (pthread_create(&r.thread, NULL, router_main, NULL) != 0) {
        jack_client_close(r.client);
        r.client = NULL;
        return -1;
    }
    return 0;
}

void input_router_set(route_t mode) {
    if (mode < ROUTE_OFF || mode > ROUTE_PLUG) {
        mode = ROUTE_OFF;
    }
    atomic_store(&r.mode, mode);
    poke();
}

void input_router_set_device(const char *device, int pair) {
    pthread_mutex_lock(&r.lock);
    snprintf(r.device, sizeof r.device, "%s", device != NULL ? device : "");
    r.pair = pair > 0 ? pair : 0;
    pthread_mutex_unlock(&r.lock);
    poke();
}

int input_router_devices(route_device_t *out, int max) {
    if (r.client == NULL || r.gone) {
        return -1;
    }
    const char **names = NULL;
    route_port_t *ports = malloc(MAX_PORTS * sizeof *ports);
    if (ports == NULL) {
        return -1;
    }
    int n = read_graph(r.client, &names, ports, MAX_PORTS);
    char default_name[ROUTE_DEVICE_NAME];
    bool known = false;
    for (int i = 0; i < n && !known; i++) {
        // only when there is a default input to name
        if (ports[i].physical && ports[i].audio && strncmp(ports[i].name, "system:capture_", 15) == 0) {
            known = ask_default_name(default_name, sizeof default_name);
            break;
        }
    }
    int count = route_devices(ports, n, known ? default_name : NULL, out, max);
    if (names != NULL) {
        jack_free(names);
    }
    free(ports);
    return count;
}

route_t input_router_mode(void) {
    return (route_t)atomic_load(&r.mode);
}

void input_router_stop(void) {
    if (r.client == NULL) {
        return;
    }
    pthread_mutex_lock(&r.lock);
    r.stop = true;
    pthread_cond_signal(&r.cond);
    pthread_mutex_unlock(&r.lock);
    pthread_join(r.thread, NULL);
    pthread_mutex_lock(&r.lock); // input_router_load may be reading it
    jack_client_close(r.client);
    r.client = NULL;
    pthread_mutex_unlock(&r.lock);
}

bool input_router_load(float *load, unsigned *dropouts) {
    pthread_mutex_lock(&r.lock);
    bool up = r.client != NULL && !r.gone;
    if (up) {
        *load = jack_cpu_load(r.client);
        *dropouts = atomic_load(&r.dropouts);
    }
    pthread_mutex_unlock(&r.lock);
    return up;
}

bool input_router_now(int *rate, int *frames) {
    if (r.client == NULL) {
        return false;
    }
    *rate = (int)jack_get_sample_rate(r.client);
    *frames = (int)jack_get_buffer_size(r.client);
    return true;
}
