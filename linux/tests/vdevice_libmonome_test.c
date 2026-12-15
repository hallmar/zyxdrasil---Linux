// libmonome opens the virtual grid and arc (src/grid) as norns does: monome_open on the
// terminal's path, with src/grid/serial_hook.c answering for its serial (linked into this
// program as into norns; without it libmonome opens neither). Then lights go out to the
// device, and keys and rings come back as libmonome's events. Needs libmonome
// (linux/setup-deps.sh).

#define _GNU_SOURCE

#include <monome.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "vdevice.h"

static int wrong = 0;

static void expect(bool ok, const char *what) {
    if (!ok) {
        printf("wrong: %s\n", what);
        wrong++;
    }
}

// the device's thread tells of lit_count; here they are only counted
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cond = PTHREAD_COND_INITIALIZER;
static int lit_count = 0;

static void changed(void *context) {
    (void)context;
    pthread_mutex_lock(&lock);
    lit_count++;
    pthread_cond_broadcast(&cond);
    pthread_mutex_unlock(&lock);
}

// deadline the lights satisfy `ok`, at most a second
static bool lights_until(vdevice_t *d, bool (*ok)(const mext_t *)) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += 1;
    mext_t now;
    for (;;) {
        vdevice_lights(d, &now);
        if (ok(&now)) {
            return true;
        }
        pthread_mutex_lock(&lock);
        int seen = lit_count;
        int r = 0;
        while (lit_count == seen && r == 0) {
            r = pthread_cond_timedwait(&cond, &lock, &deadline);
        }
        pthread_mutex_unlock(&lock);
        if (r != 0) {
            vdevice_lights(d, &now);
            return ok(&now);
        }
    }
}

// libmonome's next event, waiting up to a second
static monome_event_t last;
static int events = 0;

static void heard(const monome_event_t *e, void *data) {
    (void)data;
    last = *e;
    events++;
}

static bool next_event(monome_t *host) {
    int before = events;
    for (int tries = 0; tries < 20 && events == before; tries++) {
        struct pollfd p = {.fd = monome_get_fd(host), .events = POLLIN};
        if (poll(&p, 1, 50) > 0) {
            monome_event_handle_next(host);
        }
    }
    return events > before;
}

static bool lit_set(const mext_t *now) {
    return now->keys[7][15] == 9;
}

static bool lit_block(const mext_t *now) {
    return now->keys[0][8] == 3 && now->keys[7][15] == 3 && now->keys[0][7] == 0;
}

static void grid(void) {
    vdevice_t *d = vdevice_open("virtual grid", "m4800128", 16, 8, 0, changed, NULL);
    expect(d != NULL, "the grid opens");
    if (d == NULL) {
        return;
    }
    monome_t *host = monome_open(vdevice_path(d));
    expect(host != NULL, "libmonome opens the grid");
    if (host == NULL) {
        vdevice_close(d);
        return;
    }
    expect(monome_get_cols(host) == 16 && monome_get_rows(host) == 8, "its size, 16 x 8");
    expect(strcmp(monome_get_friendly_name(host), "virtual grid") == 0, "its name");
    expect(strcmp(monome_get_serial(host), "m4800128") == 0, "its serial");
    expect(strcmp(monome_get_proto(host), "mext") == 0, "spoken to in mext");

    // lights, as norns sends them: one level, then a block of block (norns' refresh)
    monome_led_level_set(host, 15, 7, 9);
    expect(lights_until(d, lit_set), "a level reaches the grid");
    uint8_t block[64];
    memset(block, 3, sizeof block);
    monome_led_level_map(host, 8, 0, block);
    expect(lights_until(d, lit_block), "a block of block reaches the grid");

    // keys
    monome_register_handler(host, MONOME_BUTTON_DOWN, heard, NULL);
    monome_register_handler(host, MONOME_BUTTON_UP, heard, NULL);
    vdevice_key(d, 13, 6, true);
    expect(next_event(host) && last.event_type == MONOME_BUTTON_DOWN && last.grid.x == 13 && last.grid.y == 6,
           "a key down reaches libmonome");
    vdevice_key(d, 13, 6, false);
    expect(next_event(host) && last.event_type == MONOME_BUTTON_UP && last.grid.x == 13, "and up");

    // norns lets go first, then the device closes
    monome_close(host);
    vdevice_close(d);
}

static bool ring_lit(const mext_t *now) {
    return now->ring[2][0] == 15 && now->ring[2][63] == 1;
}

static void arc(void) {
    vdevice_t *d = vdevice_open("virtual arc", "m4800004", 0, 0, 4, changed, NULL);
    expect(d != NULL, "the arc opens");
    if (d == NULL) {
        return;
    }
    monome_t *host = monome_open(vdevice_path(d));
    expect(host != NULL, "libmonome opens the arc");
    if (host == NULL) {
        vdevice_close(d);
        return;
    }
    // norns takes 0 x 0 for an arc
    expect(monome_get_cols(host) == 0 && monome_get_rows(host) == 0, "an arc: no size");
    uint8_t block[64];
    for (int i = 0; i < 64; i++) {
        block[i] = (uint8_t)(i == 0 ? 15 : 1);
    }
    monome_led_ring_map(host, 2, block);
    expect(lights_until(d, ring_lit), "a ring's block reach the arc");

    monome_register_handler(host, MONOME_ENCODER_DELTA, heard, NULL);
    monome_register_handler(host, MONOME_ENCODER_KEY_DOWN, heard, NULL);
    vdevice_turn(d, 3, -2);
    expect(next_event(host) && last.event_type == MONOME_ENCODER_DELTA && last.encoder.number == 3 &&
               last.encoder.delta == -2,
           "a turn reaches libmonome");
    vdevice_push(d, 1, true);
    expect(next_event(host) && last.event_type == MONOME_ENCODER_KEY_DOWN && last.encoder.number == 1, "a push");

    monome_close(host);
    vdevice_close(d);
}

int main(void) {
    grid();
    arc();
    // any other path goes to libmonome's own lookup: not a monome, so not opened
    expect(monome_open("/dev/null") == NULL, "another tty is left to libmonome");
    if (wrong == 0) {
        printf("libmonome opens the virtual grid and arc: all right\n");
    }
    return wrong == 0 ? 0 : 1;
}
