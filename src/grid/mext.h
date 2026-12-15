// The device's side of monome's serial protocol, "mext": what a grid or an arc says to
// libmonome, and what it does with what libmonome sends. No I/O here: the bytes come in
// through mext_take, and the replies and key messages go out through a buffer the caller
// writes on (vdevice.h does, over a pseudo terminal).
//
// A message is one byte, the section in its upper four bits and the command in its lower
// four, then a payload whose length the header says. From the host:
//   0x0_  system: 0 what are you, 1 your name, 5 your size (the rest are taken and ignored)
//   0x1_  grid lights: 0/1 one off/on, 2/3 all off/on, 4 an 8x8 block of bits, 5/6 a row
//         or column of 8 bits, 7 brightness, 8 one level, 9 all one level, A an 8x8 block of
//         levels, B/C a row or column of 8 levels (levels 0-15, two to a byte, the first in
//         the upper half)
//   0x8_  tilt: switched on and off (a virtual grid has none)
//   0x9_  arc rings: 0 one light, 1 the whole ring, 2 all 64 levels, 3 a run of lights,
//         4 brightness
// To the host:
//   0x00 section count  0x01 32-byte name  0x03 cols rows
//   0x20/0x21 x y       a key let go / pressed
//   0x50 n delta        a ring turned (delta: signed); 0x51/0x52 n its push let go / down

#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MEXT_SIDE_MAX 16  // a grid is at most 16 x 16 keys
#define MEXT_RINGS_MAX 4  // an arc has at most 4 rings
#define MEXT_RING_LIGHTS 64
#define MEXT_NAME_MAX 32
#define MEXT_LONGEST 35   // the longest message: 0x1A's header and 34 bytes

typedef struct {
    // what the device is
    char name[MEXT_NAME_MAX + 1];
    int cols, rows; // a grid; 0 x 0 for an arc
    int rings;      // an arc's rings; 0 for a grid

    // its lights, 0-15, and their brightness (0-15)
    uint8_t keys[MEXT_SIDE_MAX][MEXT_SIDE_MAX]; // [row][col]
    uint8_t ring[MEXT_RINGS_MAX][MEXT_RING_LIGHTS];
    int brightness;

    // a message coming in, in pieces
    uint8_t part[MEXT_LONGEST];
    size_t have;
} mext_t;

// a grid of cols x rows (each 1-16) or, with rings 1-4, an arc. name: what libmonome reports
// as its name (at most 32 bytes are kept). every light off, full brightness
void mext_init(mext_t *m, const char *name, int cols, int rows, int rings);

// the host's bytes, any amount at a time. replies go into out (up to room bytes; what doesn't
// fit is dropped), and *wrote says how many. true when a light changed
bool mext_take(mext_t *m, const uint8_t *in, size_t n, uint8_t *out, size_t room, size_t *wrote);

// a message for the host; how long it is (0 when the key or ring isn't on the device)
size_t mext_key(const mext_t *m, uint8_t out[3], int x, int y, bool down);
size_t mext_turn(const mext_t *m, uint8_t out[3], int ring, int delta);
size_t mext_push(const mext_t *m, uint8_t out[2], int ring, bool down);

#ifdef __cplusplus
}
#endif
