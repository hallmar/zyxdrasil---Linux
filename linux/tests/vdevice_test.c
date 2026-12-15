// The virtual grid and arc's protocol (src/grid/mext.c), and the device over its pseudo
// terminal (src/grid/vdevice.c), with this test as the host. No libmonome needed:
// vdevice_libmonome_test.c has libmonome itself open them.

#define _GNU_SOURCE

#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

#include "mext.h"
#include "vdevice.h"

static int wrong = 0;

static void expect(bool ok, const char *what) {
    if (!ok) {
        printf("wrong: %s\n", what);
        wrong++;
    }
}

// feeds bytes, and checks the reply is exactly `want` (n bytes)
static bool feed(mext_t *m, const uint8_t *in, size_t n, const uint8_t *want, size_t want_n) {
    uint8_t out[64];
    size_t wrote = 99;
    bool lit = mext_take(m, in, n, out, sizeof out, &wrote);
    expect(wrote == want_n && (want_n == 0 || memcmp(out, want, want_n) == 0), "the reply");
    return lit;
}

static void grid_protocol(void) {
    mext_t m;
    mext_init(&m, "virtual grid", 16, 8, 0);

    // what it is, its name, its size
    feed(&m, (uint8_t[]){0x00}, 1, (uint8_t[]){0x00, 0x02, 0x01}, 3);
    uint8_t name[33] = {0x01, 'v', 'i', 'r', 't', 'u', 'a', 'l', ' ', 'g', 'r', 'i', 'd'};
    feed(&m, (uint8_t[]){0x01}, 1, name, 33);
    feed(&m, (uint8_t[]){0x05}, 1, (uint8_t[]){0x03, 16, 8}, 3);
    // the three questions at once, as libmonome asks them
    uint8_t all[3 + 33 + 3];
    memcpy(all, (uint8_t[]){0x00, 0x02, 0x01}, 3);
    memcpy(all + 3, name, 33);
    memcpy(all + 36, (uint8_t[]){0x03, 16, 8}, 3);
    feed(&m, (uint8_t[]){0x00, 0x01, 0x05}, 3, all, sizeof all);

    // one level, and the same again lit_count nothing
    expect(feed(&m, (uint8_t[]){0x18, 3, 2, 9}, 4, NULL, 0), "level set lights");
    expect(m.keys[2][3] == 9, "level set: the key at 3,2");
    expect(!feed(&m, (uint8_t[]){0x18, 3, 2, 9}, 4, NULL, 0), "the same level again: no change");

    // a message in pieces
    expect(!feed(&m, (uint8_t[]){0x18, 15}, 2, NULL, 0), "half a message: nothing yet");
    expect(feed(&m, (uint8_t[]){7, 4}, 2, NULL, 0), "its other half");
    expect(m.keys[7][15] == 4, "level set in pieces");

    // off the grid: nothing
    expect(!feed(&m, (uint8_t[]){0x18, 16, 0, 15}, 4, NULL, 0), "a key past the edge");

    // all, then a block of levels at 8,0 (two to a byte, the first in the upper half)
    feed(&m, (uint8_t[]){0x19, 0}, 2, NULL, 0);
    uint8_t block[35] = {0x1A, 8, 0};
    block[3] = 0xF1;  // levels 15 and 1: keys 8,0 and 9,0
    block[34] = 0x0C; // the last two: 14,7 and 15,7
    feed(&m, block, sizeof block, NULL, 0);
    expect(m.keys[0][8] == 15 && m.keys[0][9] == 1, "a block's first two");
    expect(m.keys[7][14] == 0 && m.keys[7][15] == 12, "a block's last two");
    expect(m.keys[0][0] == 0 && m.keys[0][10] == 0, "a block leaves the rest");

    // bits: a block (lowest bit leftmost), a row, a column, one on, one off, all on
    feed(&m, (uint8_t[]){0x12}, 1, NULL, 0);
    feed(&m, (uint8_t[]){0x14, 0, 0, 0x81, 0, 0, 0, 0, 0, 0, 0x01}, 11, NULL, 0);
    expect(m.keys[0][0] == 15 && m.keys[0][7] == 15 && m.keys[0][1] == 0 && m.keys[7][0] == 15,
           "a block of bits");
    feed(&m, (uint8_t[]){0x15, 8, 3, 0x03}, 4, NULL, 0);
    expect(m.keys[3][8] == 15 && m.keys[3][9] == 15 && m.keys[3][10] == 0, "a row of bits");
    feed(&m, (uint8_t[]){0x16, 12, 0, 0x80}, 4, NULL, 0);
    expect(m.keys[7][12] == 15 && m.keys[6][12] == 0, "a column of bits");
    feed(&m, (uint8_t[]){0x11, 5, 5}, 3, NULL, 0);
    feed(&m, (uint8_t[]){0x10, 0, 0}, 3, NULL, 0);
    expect(m.keys[5][5] == 15 && m.keys[0][0] == 0, "one on, one off");
    feed(&m, (uint8_t[]){0x13}, 1, NULL, 0);
    expect(m.keys[4][4] == 15 && m.keys[7][15] == 15, "all on");

    // a row and a column of levels
    feed(&m, (uint8_t[]){0x19, 0}, 2, NULL, 0);
    feed(&m, (uint8_t[]){0x1B, 0, 1, 0x12, 0x34, 0x56, 0x78}, 7, NULL, 0);
    expect(m.keys[1][0] == 1 && m.keys[1][1] == 2 && m.keys[1][7] == 8, "a row of levels");
    feed(&m, (uint8_t[]){0x1C, 15, 0, 0xAB, 0, 0, 0x0F}, 7, NULL, 0);
    expect(m.keys[0][15] == 10 && m.keys[1][15] == 11 && m.keys[7][15] == 15, "a column of levels");

    // brightness; tilt switched on, and an unknown header, are taken and skipped
    expect(feed(&m, (uint8_t[]){0x17, 6}, 2, NULL, 0) && m.brightness == 6, "brightness");
    feed(&m, (uint8_t[]){0x81, 0, 0xEE, 0x18, 1, 1, 3}, 7, NULL, 0);
    expect(m.keys[1][1] == 3, "after tilt and an unknown header, the next message");

    // ring messages mean nothing to a grid
    expect(!feed(&m, (uint8_t[]){0x91, 0, 15}, 3, NULL, 0), "a ring message to a grid");

    // keys to the host
    uint8_t key[3];
    expect(mext_key(&m, key, 15, 7, true) == 3 && memcmp(key, (uint8_t[]){0x21, 15, 7}, 3) == 0, "a key down");
    expect(mext_key(&m, key, 0, 0, false) == 3 && memcmp(key, (uint8_t[]){0x20, 0, 0}, 3) == 0, "a key up");
    expect(mext_key(&m, key, 16, 0, true) == 0 && mext_key(&m, key, 0, 8, true) == 0, "no key past the edge");
    expect(mext_turn(&m, key, 0, 1) == 0, "a grid has no rings");

    // the reply that doesn't fit is dropped whole
    uint8_t small[2];
    size_t wrote = 9;
    mext_take(&m, (uint8_t[]){0x05}, 1, small, sizeof small, &wrote);
    expect(wrote == 0, "no room: no reply");

    // sizes
    mext_init(&m, "g", 8, 8, 0);
    feed(&m, (uint8_t[]){0x05}, 1, (uint8_t[]){0x03, 8, 8}, 3);
    mext_init(&m, "g", 16, 16, 0);
    feed(&m, (uint8_t[]){0x05}, 1, (uint8_t[]){0x03, 16, 16}, 3);
    expect(feed(&m, (uint8_t[]){0x18, 15, 15, 2}, 4, NULL, 0) && m.keys[15][15] == 2, "a 256's last key");
}

static void arc_protocol(void) {
    mext_t m;
    mext_init(&m, "virtual arc", 0, 0, 4);
    feed(&m, (uint8_t[]){0x00}, 1, (uint8_t[]){0x00, 0x05, 0x04}, 3);
    feed(&m, (uint8_t[]){0x05}, 1, (uint8_t[]){0x03, 0, 0}, 3);

    expect(feed(&m, (uint8_t[]){0x90, 1, 63, 12}, 4, NULL, 0) && m.ring[1][63] == 12, "one light");
    feed(&m, (uint8_t[]){0x91, 2, 5}, 3, NULL, 0);
    expect(m.ring[2][0] == 5 && m.ring[2][63] == 5 && m.ring[1][0] == 0, "a whole ring");
    uint8_t map[34] = {0x92, 3, 0xF0};
    map[33] = 0x07;
    feed(&m, map, sizeof map, NULL, 0);
    expect(m.ring[3][0] == 15 && m.ring[3][1] == 0 && m.ring[3][63] == 7, "a ring's 64 levels");

    // a run round past the top: 62, 63, 0, 1
    feed(&m, (uint8_t[]){0x91, 0, 0}, 3, NULL, 0);
    feed(&m, (uint8_t[]){0x93, 0, 62, 1, 9}, 5, NULL, 0);
    expect(m.ring[0][62] == 9 && m.ring[0][63] == 9 && m.ring[0][0] == 9 && m.ring[0][1] == 9 && m.ring[0][2] == 0 &&
               m.ring[0][61] == 0,
           "a run round the top");
    feed(&m, (uint8_t[]){0x93, 0, 10, 10, 4}, 5, NULL, 0);
    expect(m.ring[0][10] == 4 && m.ring[0][11] == 0, "a run of one");
    expect(!feed(&m, (uint8_t[]){0x90, 4, 0, 15}, 4, NULL, 0), "a fifth ring");
    expect(!feed(&m, (uint8_t[]){0x18, 0, 0, 15}, 4, NULL, 0), "a grid message to an arc");
    expect(feed(&m, (uint8_t[]){0x94, 3, 0}, 3, NULL, 0) && m.brightness == 3, "ring brightness");

    uint8_t msg[3];
    expect(mext_turn(&m, msg, 2, -3) == 3 && memcmp(msg, (uint8_t[]){0x50, 2, 0xFD}, 3) == 0, "a turn back");
    expect(mext_turn(&m, msg, 0, 500) == 3 && msg[2] == 127, "a big turn, as far as a byte goes");
    expect(mext_turn(&m, msg, 4, 1) == 0, "no fifth ring to turn");
    expect(mext_push(&m, msg, 1, true) == 2 && memcmp(msg, (uint8_t[]){0x52, 1}, 2) == 0, "a push");
    expect(mext_push(&m, msg, 1, false) == 2 && memcmp(msg, (uint8_t[]){0x51, 1}, 2) == 0, "let go");
    expect(mext_key(&m, msg, 0, 0, true) == 0, "an arc has no keys");
}

// --- the device over its terminal ----------------------------------------------------------

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cond = PTHREAD_COND_INITIALIZER;
static int lit_count = 0;

static void changed(void *context) {
    (void)context;
    pthread_mutex_lock(&lock);
    lit_count++;
    pthread_cond_signal(&cond);
    pthread_mutex_unlock(&lock);
}

static bool wait_changes(int n) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += 2;
    pthread_mutex_lock(&lock);
    while (lit_count < n) {
        if (pthread_cond_timedwait(&cond, &lock, &deadline) != 0) {
            break;
        }
    }
    bool ok = lit_count >= n;
    pthread_mutex_unlock(&lock);
    return ok;
}

// reads n bytes from the device, waiting up to a second
static bool read_n(int fd, uint8_t *buf, size_t n) {
    size_t have = 0;
    while (have < n) {
        struct pollfd p = {.fd = fd, .events = POLLIN};
        if (poll(&p, 1, 1000) <= 0) {
            return false;
        }
        ssize_t got = read(fd, buf + have, n - have);
        if (got <= 0) {
            return false;
        }
        have += (size_t)got;
    }
    return true;
}

static void over_the_terminal(void) {
    vdevice_t *d = vdevice_open("virtual grid", "m4800128", 16, 8, 0, changed, NULL);
    expect(d != NULL, "the device opens");
    if (d == NULL) {
        return;
    }
    const char *path = vdevice_path(d);
    expect(strncmp(path, "/dev/pts/", 9) == 0, "a pseudo terminal");
    struct stat st;
    expect(stat(path, &st) == 0 && (st.st_mode & 077) == 0, "only this user may open it");

    char *serial = vdevice_serial(path);
    expect(serial != NULL && strcmp(serial, "m4800128") == 0, "its serial by its path");
    free(serial);
    expect(vdevice_serial("/dev/pts/nothing") == NULL, "no serial for another path");

    int host = open(path, O_RDWR | O_NOCTTY);
    expect(host >= 0, "the host opens it");
    struct termios raw;
    tcgetattr(host, &raw);
    cfmakeraw(&raw);
    tcsetattr(host, TCSANOW, &raw);

    uint8_t got[8];
    expect(write(host, (uint8_t[]){0x05}, 1) == 1, "asks the size");
    expect(read_n(host, got, 3) && memcmp(got, (uint8_t[]){0x03, 16, 8}, 3) == 0, "its size, over the terminal");

    expect(write(host, (uint8_t[]){0x18, 4, 5, 11}, 4) == 4, "sets a level");
    expect(wait_changes(1), "told of the change");
    mext_t lights;
    vdevice_lights(d, &lights);
    expect(lights.keys[5][4] == 11, "the level, as the window sees it");

    vdevice_key(d, 2, 3, true);
    vdevice_key(d, 2, 3, false);
    vdevice_key(d, 99, 3, true); // past the edge: nothing
    expect(read_n(host, got, 6) && memcmp(got, (uint8_t[]){0x21, 2, 3, 0x20, 2, 3}, 6) == 0, "a key, down and up");
    struct pollfd p = {.fd = host, .events = POLLIN};
    expect(poll(&p, 1, 100) == 0, "nothing for a key past the edge");

    close(host);
    // with the host gone, the device still answers the next one
    host = open(path, O_RDWR | O_NOCTTY);
    tcsetattr(host, TCSANOW, &raw);
    expect(write(host, (uint8_t[]){0x00}, 1) == 1 && read_n(host, got, 3) && got[0] == 0x00, "answers a second host");
    close(host);

    vdevice_close(d);
    expect(vdevice_serial(path) == NULL, "forgotten when closed");
    vdevice_close(NULL);
}

int main(void) {
    grid_protocol();
    arc_protocol();
    over_the_terminal();
    if (wrong == 0) {
        printf("virtual grid and arc: all right\n");
    }
    return wrong == 0 ? 0 : 1;
}
