// A monome grid or arc with no hardware: a pseudo terminal that answers as one (mext.h), so
// libmonome, and so norns, open it as they open one on USB.
//
// The terminal's path (/dev/pts/N) is what norns is given (dev_list_add). A thread of the
// device's own answers what libmonome sends and keeps the lights; keys and rings go to
// libmonome from whichever thread calls vdevice_key and the rest.
//
// libmonome picks the protocol from the serial number udev knows for a tty, and udev knows
// nothing of pseudo terminals: vdevice_serial gives the serial of an open device by its path,
// for monome_serial.c, which answers libmonome's question in its place.
//
// Order matters at the end: norns lets go of the device first (dev_list_remove), then
// vdevice_close. A terminal closed under libmonome would leave its reading thread spinning.

#pragma once

#include <stdbool.h>
#include <stdint.h>

#include "mext.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct vdevice vdevice_t;

// a grid of cols x rows, or an arc of `rings` rings (cols and rows are then ignored).
// name: what libmonome will call it; serial: "m" and digits (libmonome's sign of a mext
// device), one per device. changed(context) is called on the device's thread when a light
// changes. NULL when it can't be made
vdevice_t *vdevice_open(const char *name, const char *serial, int cols, int rows, int rings,
                        void (*changed)(void *context), void *context);

// where norns finds it
const char *vdevice_path(const vdevice_t *d);

// a key pressed (down) or let go; a ring turned by delta steps; a ring's push
void vdevice_key(vdevice_t *d, int x, int y, bool down);
void vdevice_turn(vdevice_t *d, int ring, int delta);
void vdevice_push(vdevice_t *d, int ring, bool down);

// the lights as they are now (a copy)
void vdevice_lights(vdevice_t *d, mext_t *out);

// stops its thread and closes the terminal. NULL is fine
void vdevice_close(vdevice_t *d);

// the serial of the open device at this path, as a string the caller frees; NULL for none
char *vdevice_serial(const char *path);

#ifdef __cplusplus
}
#endif
