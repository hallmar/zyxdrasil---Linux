// libmonome asks monome_platform_get_dev_serial(path) which protocol a tty speaks: on Linux
// it asks udev for the tty's serial number. udev knows nothing of pseudo terminals, so the
// virtual grid and arc (vdevice.h) would never open.
//
// libmonome calls the function by name, and a program's own definition of a name comes first:
// the linker exports this one from norns, as a library norns links (libmonome) uses the
// name. It answers for the virtual devices, and hands every other path on to libmonome's
// own function (the next definition after norns: dlsym RTLD_NEXT), so a grid or arc on USB
// is found as before. libmonome frees the string it gets.

#ifndef _GNU_SOURCE
#define _GNU_SOURCE // RTLD_NEXT
#endif

#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>

#include "vdevice.h"

typedef char *(*serial_fn)(const char *);

static serial_fn libmonome = NULL;
static pthread_once_t found = PTHREAD_ONCE_INIT;

static void find_libmonome(void) {
    libmonome = (serial_fn)dlsym(RTLD_NEXT, "monome_platform_get_dev_serial");
}

__attribute__((visibility("default"))) char *monome_platform_get_dev_serial(const char *path) {
    char *ours = vdevice_serial(path);
    if (ours != NULL) {
        return ours;
    }
    pthread_once(&found, find_libmonome);
    return libmonome != NULL && libmonome != monome_platform_get_dev_serial ? libmonome(path) : NULL;
}
