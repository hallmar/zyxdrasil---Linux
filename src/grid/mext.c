// The device's side of mext: see mext.h.

#include "mext.h"

#include <string.h>

enum {
    SYSTEM = 0x0,
    GRID_LIGHTS = 0x1,
    GRID_KEYS = 0x2,
    RINGS_IN = 0x5,
    TILT = 0x8,
    RINGS = 0x9,
};

// how many bytes follow the header, for every header the host sends; -1 for one this side
// doesn't know (it is skipped as a header alone, as libmonome does with its unknown ones)
static int payload_after(uint8_t header) {
    int section = header >> 4, command = header & 0xf;
    switch (section) {
    case SYSTEM: {
        // 2 set the name, 4 set an offset, 6 set the size, 8 set the address
        static const int sys[16] = {0, 0, 32, 0, 3, 0, 2, 0, 2, -1, -1, -1, -1, -1, -1, 0};
        return sys[command];
    }
    case GRID_LIGHTS: {
        static const int grid[16] = {2, 2, 0, 0, 10, 3, 3, 1, 3, 1, 34, 6, 6, -1, -1, -1};
        return grid[command];
    }
    case TILT:
        return command == 0 ? 0 : command <= 2 ? 1 : -1;
    case RINGS: {
        static const int rings[16] = {3, 2, 33, 4, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
        return rings[command];
    }
    default:
        return -1;
    }
}

void mext_init(mext_t *m, const char *name, int cols, int rows, int rings) {
    memset(m, 0, sizeof *m);
    strncpy(m->name, name != NULL ? name : "", MEXT_NAME_MAX);
    if (rings > 0) {
        m->rings = rings < MEXT_RINGS_MAX ? rings : MEXT_RINGS_MAX;
    } else {
        m->cols = cols < 1 ? 1 : cols > MEXT_SIDE_MAX ? MEXT_SIDE_MAX : cols;
        m->rows = rows < 1 ? 1 : rows > MEXT_SIDE_MAX ? MEXT_SIDE_MAX : rows;
    }
    m->brightness = 15;
}

// --- what the host's messages do -------------------------------------------------------------

typedef struct {
    uint8_t *at;
    size_t room;
    size_t used;
} reply_t;

static void say(reply_t *r, const uint8_t *bytes, size_t n) {
    if (r->room - r->used < n) {
        return; // no room for the whole message: none of it
    }
    memcpy(r->at + r->used, bytes, n);
    r->used += n;
}

// one key's light, if the grid has that key; true when it changed
static bool light(mext_t *m, int x, int y, int level) {
    if (x < 0 || y < 0 || x >= m->cols || y >= m->rows) {
        return false;
    }
    uint8_t v = (uint8_t)(level & 0xf);
    bool changed = m->keys[y][x] != v;
    m->keys[y][x] = v;
    return changed;
}

static bool light_all(mext_t *m, int level) {
    bool changed = false;
    for (int y = 0; y < m->rows; y++) {
        for (int x = 0; x < m->cols; x++) {
            changed |= light(m, x, y, level);
        }
    }
    return changed;
}

// the level of light i of n, two to a byte, the first in the upper half
static int nibble(const uint8_t *packed, int i) {
    return i % 2 == 0 ? packed[i / 2] >> 4 : packed[i / 2] & 0xf;
}

static void answer_system(const mext_t *m, int command, reply_t *r) {
    if (command == 0x0) {
        // what it is made of: lights and keys for a grid, rings for an arc
        uint8_t what[3] = {0x00, m->rings > 0 ? RINGS_IN : GRID_KEYS, m->rings > 0 ? (uint8_t)m->rings : 1};
        say(r, what, sizeof what);
    } else if (command == 0x1) {
        uint8_t name[1 + MEXT_NAME_MAX] = {0x01};
        memcpy(name + 1, m->name, strlen(m->name));
        say(r, name, sizeof name);
    } else if (command == 0x5) {
        uint8_t size[3] = {0x03, (uint8_t)m->cols, (uint8_t)m->rows};
        say(r, size, sizeof size);
    }
}

static bool grid_lights(mext_t *m, int command, const uint8_t *p) {
    bool changed = false;
    switch (command) {
    case 0x0: // one off
    case 0x1: // one on
        return light(m, p[0], p[1], command == 0x1 ? 15 : 0);
    case 0x2:
    case 0x3:
        return light_all(m, command == 0x3 ? 15 : 0);
    case 0x4: // 8 rows of 8 bits, the lowest bit leftmost
        for (int y = 0; y < 8; y++) {
            for (int x = 0; x < 8; x++) {
                changed |= light(m, p[0] + x, p[1] + y, (p[2 + y] >> x & 1) ? 15 : 0);
            }
        }
        return changed;
    case 0x5: // a row of 8 from x
    case 0x6: // a column of 8 from y
        for (int i = 0; i < 8; i++) {
            int on = (p[2] >> i & 1) ? 15 : 0;
            changed |= command == 0x5 ? light(m, p[0] + i, p[1], on) : light(m, p[0], p[1] + i, on);
        }
        return changed;
    case 0x7:
        changed = m->brightness != (p[0] & 0xf);
        m->brightness = p[0] & 0xf;
        return changed;
    case 0x8:
        return light(m, p[0], p[1], p[2]);
    case 0x9:
        return light_all(m, p[0]);
    case 0xA: // 8 x 8 levels, row after row
        for (int i = 0; i < 64; i++) {
            changed |= light(m, p[0] + i % 8, p[1] + i / 8, nibble(p + 2, i));
        }
        return changed;
    case 0xB:
    case 0xC:
        for (int i = 0; i < 8; i++) {
            int level = nibble(p + 2, i);
            changed |= command == 0xB ? light(m, p[0] + i, p[1], level) : light(m, p[0], p[1] + i, level);
        }
        return changed;
    default:
        return false;
    }
}

static bool ring_light(mext_t *m, int n, int i, int level) {
    uint8_t v = (uint8_t)(level & 0xf);
    uint8_t *at = &m->ring[n][i & (MEXT_RING_LIGHTS - 1)];
    bool changed = *at != v;
    *at = v;
    return changed;
}

static bool ring_lights(mext_t *m, int command, const uint8_t *p) {
    bool changed = false;
    if (command == 0x4) {
        changed = m->brightness != (p[0] & 0xf);
        m->brightness = p[0] & 0xf;
        return changed;
    }
    int n = p[0];
    if (n >= m->rings) {
        return false;
    }
    switch (command) {
    case 0x0:
        return ring_light(m, n, p[1], p[2]);
    case 0x1:
        for (int i = 0; i < MEXT_RING_LIGHTS; i++) {
            changed |= ring_light(m, n, i, p[1]);
        }
        return changed;
    case 0x2:
        for (int i = 0; i < MEXT_RING_LIGHTS; i++) {
            changed |= ring_light(m, n, i, nibble(p + 1, i));
        }
        return changed;
    case 0x3: // from start to end, both lit, clockwise and round past 63
        for (int i = p[1] & 63, steps = 0; steps < MEXT_RING_LIGHTS; i = (i + 1) & 63, steps++) {
            changed |= ring_light(m, n, i, p[3]);
            if (i == (p[2] & 63)) {
                break;
            }
        }
        return changed;
    default:
        return false;
    }
}

// a whole message: part[0] the header, then its payload
static bool act(mext_t *m, const uint8_t *msg, reply_t *r) {
    int section = msg[0] >> 4, command = msg[0] & 0xf;
    switch (section) {
    case SYSTEM:
        answer_system(m, command, r);
        return false;
    case GRID_LIGHTS:
        return m->rings == 0 && grid_lights(m, command, msg + 1);
    case RINGS:
        return m->rings > 0 && ring_lights(m, command, msg + 1);
    default:
        return false; // tilt, and what this side doesn't know
    }
}

bool mext_take(mext_t *m, const uint8_t *in, size_t n, uint8_t *out, size_t room, size_t *wrote) {
    reply_t r = {out, out != NULL ? room : 0, 0};
    bool changed = false;
    for (size_t i = 0; i < n; i++) {
        m->part[m->have++] = in[i];
        int after = payload_after(m->part[0]);
        if (after < 0) {
            m->have = 0;
            continue;
        }
        if (m->have < (size_t)after + 1) {
            continue;
        }
        changed |= act(m, m->part, &r);
        m->have = 0;
    }
    if (wrote != NULL) {
        *wrote = r.used;
    }
    return changed;
}

// --- to the host --------------------------------------------------------------------------------

size_t mext_key(const mext_t *m, uint8_t out[3], int x, int y, bool down) {
    if (m->rings > 0 || x < 0 || y < 0 || x >= m->cols || y >= m->rows) {
        return 0;
    }
    const uint8_t key[3] = {(uint8_t)(GRID_KEYS << 4 | (down ? 1 : 0)), (uint8_t)x, (uint8_t)y};
    memcpy(out, key, sizeof key);
    return sizeof key;
}

size_t mext_turn(const mext_t *m, uint8_t out[3], int ring, int delta) {
    if (ring < 0 || ring >= m->rings || delta == 0) {
        return 0;
    }
    delta = delta < -128 ? -128 : delta > 127 ? 127 : delta;
    out[0] = RINGS_IN << 4;
    out[1] = (uint8_t)ring;
    out[2] = (uint8_t)(int8_t)delta;
    return 3;
}

size_t mext_push(const mext_t *m, uint8_t out[2], int ring, bool down) {
    if (ring < 0 || ring >= m->rings) {
        return 0;
    }
    out[0] = (uint8_t)(RINGS_IN << 4 | (down ? 2 : 1));
    out[1] = (uint8_t)ring;
    return 2;
}
