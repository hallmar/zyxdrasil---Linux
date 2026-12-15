// A monome device with no hardware: see vdevice.h.

#ifndef _GNU_SOURCE
#define _GNU_SOURCE // posix_openpt and the rest, pthread_setname_np
#endif

#include "vdevice.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

struct vdevice {
    int host;   // the terminal's master side: libmonome's bytes come out of it
    int keep;   // its other side, held open: with no one on it the master only says "hung up"
    int nudge;  // an eventfd that wakes the thread to stop
    char path[64];
    char serial[24];

    pthread_t reader;
    pthread_mutex_t guard; // the protocol's state, and writing to the host
    mext_t mext;

    void (*changed)(void *);
    void *context;
};

// --- the open devices, by path (for vdevice_serial) -------------------------------------------

#define OPEN_MAX 8

static struct {
    pthread_mutex_t lock;
    vdevice_t *open[OPEN_MAX];
} known = {.lock = PTHREAD_MUTEX_INITIALIZER};

static bool remember(vdevice_t *d) {
    bool kept = false;
    pthread_mutex_lock(&known.lock);
    for (int i = 0; i < OPEN_MAX && !kept; i++) {
        if (known.open[i] == NULL) {
            known.open[i] = d;
            kept = true;
        }
    }
    pthread_mutex_unlock(&known.lock);
    return kept;
}

static void forget(vdevice_t *d) {
    pthread_mutex_lock(&known.lock);
    for (int i = 0; i < OPEN_MAX; i++) {
        if (known.open[i] == d) {
            known.open[i] = NULL;
        }
    }
    pthread_mutex_unlock(&known.lock);
}

char *vdevice_serial(const char *path) {
    char *serial = NULL;
    if (path == NULL) {
        return NULL;
    }
    pthread_mutex_lock(&known.lock);
    for (int i = 0; i < OPEN_MAX && serial == NULL; i++) {
        if (known.open[i] != NULL && strcmp(known.open[i]->path, path) == 0) {
            serial = strdup(known.open[i]->serial);
        }
    }
    pthread_mutex_unlock(&known.lock);
    return serial;
}

// --- talking to libmonome ---------------------------------------------------------------------

// with the lock held. a message goes whole or not at all: if libmonome isn't reading and the
// terminal is full, it is dropped (as a key on a grid no one listens to)
static void send_locked(vdevice_t *d, const uint8_t *bytes, size_t n) {
    while (n > 0) {
        ssize_t sent = write(d->host, bytes, n);
        if (sent < 0 && errno == EINTR) {
            continue;
        }
        if (sent <= 0) {
            return;
        }
        bytes += sent;
        n -= (size_t)sent;
    }
}

static void *device_main(void *arg) {
    vdevice_t *d = arg;
    uint8_t in[512], out[512];
    struct pollfd wait[2] = {{.fd = d->host, .events = POLLIN}, {.fd = d->nudge, .events = POLLIN}};
    for (;;) {
        if (poll(wait, 2, -1) < 0) {
            if (errno == EINTR) {
                continue;
            }
            break;
        }
        if (wait[1].revents != 0) {
            break; // vdevice_close
        }
        if ((wait[0].revents & POLLIN) == 0) {
            if (wait[0].revents != 0) {
                break; // the terminal is gone
            }
            continue;
        }
        ssize_t got = read(d->host, in, sizeof in);
        if (got <= 0) {
            if (got < 0 && (errno == EINTR || errno == EAGAIN)) {
                continue;
            }
            break;
        }
        size_t reply = 0;
        pthread_mutex_lock(&d->guard);
        bool lit = mext_take(&d->mext, in, (size_t)got, out, sizeof out, &reply);
        send_locked(d, out, reply);
        pthread_mutex_unlock(&d->guard);
        if (lit && d->changed != NULL) {
            d->changed(d->context);
        }
    }
    return NULL;
}

// --- opening and closing ---------------------------------------------------------------------

static void shut(vdevice_t *d) {
    if (d->host >= 0) {
        close(d->host);
    }
    if (d->keep >= 0) {
        close(d->keep);
    }
    if (d->nudge >= 0) {
        close(d->nudge);
    }
    pthread_mutex_destroy(&d->guard);
    free(d);
}

vdevice_t *vdevice_open(const char *name, const char *serial, int cols, int rows, int rings,
                        void (*changed)(void *context), void *context) {
    vdevice_t *d = calloc(1, sizeof *d);
    if (d == NULL) {
        return NULL;
    }
    d->host = d->keep = d->nudge = -1;
    pthread_mutex_init(&d->guard, NULL);
    mext_init(&d->mext, name, cols, rows, rings);
    snprintf(d->serial, sizeof d->serial, "%s", serial != NULL ? serial : "m0");
    d->changed = changed;
    d->context = context;

    d->host = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (d->host < 0 || grantpt(d->host) != 0 || unlockpt(d->host) != 0 ||
        ptsname_r(d->host, d->path, sizeof d->path) != 0) {
        fprintf(stderr, "virtual device: no terminal (%s)\n", strerror(errno));
        shut(d);
        return NULL;
    }
    d->keep = open(d->path, O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (d->keep < 0) {
        fprintf(stderr, "virtual device: can't open %s (%s)\n", d->path, strerror(errno));
        shut(d);
        return NULL;
    }
    // bytes as they are, no echo; and only this user may open it (the terminal group can
    // write to a new terminal otherwise)
    struct termios raw;
    if (tcgetattr(d->keep, &raw) == 0) {
        cfmakeraw(&raw);
        tcsetattr(d->keep, TCSANOW, &raw);
    }
    fchmod(d->keep, S_IRUSR | S_IWUSR);
    // a message for libmonome is never waited on
    fcntl(d->host, F_SETFL, fcntl(d->host, F_GETFL) | O_NONBLOCK);

    d->nudge = eventfd(0, EFD_CLOEXEC);
    if (d->nudge < 0 || !remember(d)) {
        shut(d);
        return NULL;
    }
    if (pthread_create(&d->reader, NULL, device_main, d) != 0) {
        forget(d);
        shut(d);
        return NULL;
    }
    pthread_setname_np(d->reader, rings > 0 ? "virtual arc" : "virtual grid");
    return d;
}

const char *vdevice_path(const vdevice_t *d) {
    return d->path;
}

void vdevice_key(vdevice_t *d, int x, int y, bool down) {
    uint8_t msg[3];
    pthread_mutex_lock(&d->guard);
    send_locked(d, msg, mext_key(&d->mext, msg, x, y, down));
    pthread_mutex_unlock(&d->guard);
}

void vdevice_turn(vdevice_t *d, int ring, int delta) {
    uint8_t msg[3];
    pthread_mutex_lock(&d->guard);
    send_locked(d, msg, mext_turn(&d->mext, msg, ring, delta));
    pthread_mutex_unlock(&d->guard);
}

void vdevice_push(vdevice_t *d, int ring, bool down) {
    uint8_t msg[2];
    pthread_mutex_lock(&d->guard);
    send_locked(d, msg, mext_push(&d->mext, msg, ring, down));
    pthread_mutex_unlock(&d->guard);
}

void vdevice_lights(vdevice_t *d, mext_t *out) {
    pthread_mutex_lock(&d->guard);
    *out = d->mext;
    pthread_mutex_unlock(&d->guard);
}

void vdevice_close(vdevice_t *d) {
    if (d == NULL) {
        return;
    }
    forget(d);
    uint64_t one = 1;
    if (write(d->nudge, &one, sizeof one) != (ssize_t)sizeof one) {
        pthread_cancel(d->reader); // no way to wake it: stopped where it waits
    }
    pthread_join(d->reader, NULL);
    shut(d);
}
