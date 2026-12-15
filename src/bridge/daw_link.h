// What the DAW plugin (src/plugin) and the bridge next to norns (src/bridge/daw_bridge.c)
// say to each other: UDP datagrams on 127.0.0.1, both on this computer, so in its own byte
// order.
//
//   plugin -> bridge  DAWLINK_SOUND  the track's audio, DAWLINK_FRAMES stereo frames
//                     DAWLINK_MIDI   MIDI bytes from the track, as they came
//                     DAWLINK_STOP   the DAW stopped playing the plugin
//   bridge -> plugin  DAWLINK_SOUND  as many frames of Zyxdrasil's sound, the same block
//                                    number, at the DAW's rate
//
// A sound datagram: the head, then `count` frames, left and right after each other
// (float). A MIDI datagram: the head, then `count` bytes.

#pragma once

#include <stdint.h>

#define DAWLINK_PORT 10200        // the bridge, on 127.0.0.1
#define DAWLINK_TAG 0x5a594458u   // "XDYZ" in memory: not main's protocol, whose plugins this
                                  // bridge ignores
#define DAWLINK_VERSION 1
#define DAWLINK_FRAMES 64         // frames in one sound datagram
#define DAWLINK_MIDI_MOST 1024    // bytes in one MIDI datagram

enum {
    DAWLINK_SOUND = 1,
    DAWLINK_MIDI = 2,
    DAWLINK_STOP = 3,
};

typedef struct {
    uint32_t tag;
    uint8_t version;
    uint8_t what;
    uint16_t count;  // frames (sound) or bytes (MIDI)
    uint32_t block;  // the plugin counts its sound datagrams; the answer has the same
    uint32_t rate;   // the DAW's sample rate
} dawlink_head_t;

#define DAWLINK_SOUND_BYTES ((int)sizeof(dawlink_head_t) + DAWLINK_FRAMES * 2 * (int)sizeof(float))
#define DAWLINK_MOST_BYTES ((int)sizeof(dawlink_head_t) + DAWLINK_MIDI_MOST)

// a head as it should be: what, count and its datagram's length agree. 0 if so
static inline int dawlink_check(const dawlink_head_t *h, long length) {
    if (length < (long)sizeof *h || h->tag != DAWLINK_TAG || h->version != DAWLINK_VERSION) {
        return -1;
    }
    switch (h->what) {
    case DAWLINK_SOUND:
        return h->count == DAWLINK_FRAMES && length == DAWLINK_SOUND_BYTES && h->rate >= 8000 &&
                       h->rate <= 384000
                   ? 0
                   : -1;
    case DAWLINK_MIDI:
        return h->count <= DAWLINK_MIDI_MOST && length == (long)sizeof *h + h->count ? 0 : -1;
    case DAWLINK_STOP:
        return length == (long)sizeof *h ? 0 : -1;
    default:
        return -1;
    }
}
