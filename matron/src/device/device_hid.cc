
#include <endian.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>

#include "device_hid.h"
#include "events.h"

// was glib's; only these two were used
typedef uint16_t guint16;
#define GINT16_TO_LE(v) htole16(v)

#ifdef NORNS_LINUX_PC
#include <mutex>
#include <set>

#include "platform/linux/linux_window.h"
#endif

#define TEST_NULL_AND_FREE(p)                                    \
    if ((p) != NULL) {                                           \
        free(p);                                                 \
    } else {                                                     \
        fprintf(stderr, "error: double free in device_hid.c\n"); \
    }

static void add_types(struct dev_hid *d) {
    struct libevdev *dev = d->dev;
    d->types = (uint8_t *)calloc(EV_MAX, sizeof(int));
    d->num_types = 0;
    for (int i = 0; i < EV_MAX; i++) {
        if (libevdev_has_event_type(dev, i)) {
            d->types[d->num_types++] = i;
        }
    }
    // d->types = (uint8_t*)realloc(d->types, d->num_types * sizeof(int));
    // ^ that looks wrong... -EB
    d->types = (uint8_t *)realloc(d->types, d->num_types * sizeof(uint8_t));
}

static void add_codes(struct dev_hid *d) {
    struct libevdev *dev = d->dev;
    d->num_codes = (int *)calloc(d->num_types, sizeof(int));
    d->codes = (dev_code_t **)calloc(d->num_types, sizeof(dev_code_t *));
    for (int i = 0; i < d->num_types; i++) {
        int max_codes, num_codes = 0;
        uint16_t *codes;
        int type = d->types[i];
        max_codes = libevdev_event_type_get_max(type);
        codes = (dev_code_t *)calloc(max_codes, sizeof(dev_code_t));

        for (int code = 0; code < max_codes; code++) {
            if (libevdev_has_event_code(dev, type, code)) {
                codes[num_codes++] = code;
            }
        }

        codes = (dev_code_t *)realloc(codes, num_codes * sizeof(dev_code_t));
        d->num_codes[i] = num_codes;
        d->codes[i] = codes;
    }
}

extern "C" void get_guid(struct libevdev *dev, guint16 *guid) {
    guid[0] = GINT16_TO_LE(libevdev_get_id_bustype(dev));
    guid[1] = 0;
    guid[2] = GINT16_TO_LE(libevdev_get_id_vendor(dev));
    guid[3] = 0;
    guid[4] = GINT16_TO_LE(libevdev_get_id_product(dev));
    guid[5] = 0;
    guid[6] = GINT16_TO_LE(libevdev_get_id_version(dev));
    guid[7] = 0;
}

extern "C" void guid_to_string(guint16 *guid, char *guidstr) {
    static const char k_rgchHexToASCII[] = "0123456789abcdef";
    int i;
    for (i = 0; i < 8; i++) {
        unsigned char c = guid[i];

        *guidstr++ = k_rgchHexToASCII[c >> 4];
        *guidstr++ = k_rgchHexToASCII[c & 0x0F];

        c = guid[i] >> 8;
        *guidstr++ = k_rgchHexToASCII[c >> 4];
        *guidstr++ = k_rgchHexToASCII[c & 0x0F];
    }
    *guidstr = '\0';
}

#ifdef NORNS_LINUX_PC
// the computer keyboard through the norns window (linux_window.h): a virtual device, so
// only keys typed into the window reach norns, and no access to /dev/input is needed

// USB HID keyboard usage -> linux key code (drivers/hid/hid-input.c, hid_keyboard[])
#define unk 0
static const uint8_t hid_keyboard[256] = {
    0, 0, 0, 0, 30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38,                     //
    50, 49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44, 2, 3,                   //
    4, 5, 6, 7, 8, 9, 10, 11, 28, 1, 14, 15, 57, 12, 13, 26,                        //
    27, 43, 43, 39, 40, 41, 51, 52, 53, 58, 59, 60, 61, 62, 63, 64,                 //
    65, 66, 67, 68, 87, 88, 99, 70, 119, 110, 102, 104, 111, 107, 109, 106,         //
    105, 108, 103, 69, 98, 55, 74, 78, 96, 79, 80, 81, 75, 76, 77, 71,              //
    72, 73, 82, 83, 86, 127, 116, 117, 183, 184, 185, 186, 187, 188, 189, 190,      //
    191, 192, 193, 194, 134, 138, 130, 132, 128, 129, 131, 137, 133, 135, 136, 113, //
    115, 114, unk, unk, unk, 121, unk, 89, 93, 124, 92, 94, 95, unk, unk, unk,      //
    122, 123, 90, 91, 85, unk, unk, unk, unk, unk, unk, unk, 111, unk, unk, unk,    //
    unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, //
    unk, unk, unk, unk, unk, unk, 179, 180, unk, unk, unk, unk, unk, unk, unk, unk, //
    unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, unk, //
    unk, unk, unk, unk, unk, unk, unk, unk, 111, unk, unk, unk, unk, unk, unk, unk, //
    29, 42, 56, 125, 97, 54, 100, 126, 164, 166, 165, 163, 161, 115, 114, 113,      //
    150, 158, 159, 128, 136, 177, 178, 176, 142, 152, 173, 140, unk, unk, unk, unk, //
};
#undef unk

static std::mutex window_keyboard_lock;
static struct dev_hid *window_keyboard = NULL;

static int window_keyboard_init(struct dev_hid *d) {
    std::set<uint16_t> keys;
    for (int u = 0; u < 256; u++) {
        if (hid_keyboard[u] != 0) {
            keys.insert(hid_keyboard[u]);
        }
    }
    d->dev = NULL;
    d->num_types = 2;
    d->types = (uint8_t *)calloc(2, sizeof(uint8_t));
    d->num_codes = (int *)calloc(2, sizeof(int));
    d->codes = (dev_code_t **)calloc(2, sizeof(dev_code_t *));
    d->types[0] = EV_SYN;
    d->num_codes[0] = 1;
    d->codes[0] = (dev_code_t *)calloc(1, sizeof(dev_code_t));
    d->types[1] = EV_KEY;
    d->num_codes[1] = (int)keys.size();
    d->codes[1] = (dev_code_t *)calloc(keys.size(), sizeof(dev_code_t));
    int c = 0;
    for (uint16_t k : keys) {
        d->codes[1][c++] = k;
    }
    d->vid = 0;
    d->pid = 0;
    guint16 raw_guid[8] = {BUS_VIRTUAL, 0, 0, 0, 0, 0, 0, 0};
    guid_to_string(raw_guid, d->guid);

    d->base.start = NULL; // events come from the window thread
    d->base.deinit = &dev_hid_deinit;
    std::lock_guard<std::mutex> g(window_keyboard_lock);
    window_keyboard = d;
    return 0;
}

extern "C" void linux_window_keyboard_event(uint16_t usage, int value) {
    std::lock_guard<std::mutex> g(window_keyboard_lock);
    if (window_keyboard == NULL || usage >= 256 || hid_keyboard[usage] == 0) {
        return;
    }
    union event_data *ev = event_data_new(EVENT_HID_EVENT);
    ev->hid_event.id = window_keyboard->base.id;
    ev->hid_event.type = EV_KEY;
    ev->hid_event.code = hid_keyboard[usage];
    ev->hid_event.value = value;
    event_post(ev);
}
#endif

int dev_hid_init(void *self) {
    struct dev_hid *d = (struct dev_hid *)self;
    struct dev_common *base = (struct dev_common *)self;
#ifdef NORNS_LINUX_PC
    if (base->path != NULL && strcmp(base->path, LINUX_WINDOW_KEYBOARD_PATH) == 0) {
        return window_keyboard_init(d);
    }
#endif
    struct libevdev *dev = NULL;
    int ret = 1;
    guint16 raw_guid[16];
    int fd = open(d->base.path, O_RDONLY);

    if (fd < 0) {
        fprintf(stderr, "failed to open hid device: %s\n", d->base.path);
        return -1;
    }

    ret = libevdev_new_from_fd(fd, &dev);
    if (ret < 0) {
        fprintf(stderr, "failed to init libevdev (%s)\n", strerror(-ret));
        return ret;
    }

    d->dev = dev;

    add_types(d);
    add_codes(d);

    d->vid = libevdev_get_id_vendor(dev);
    d->pid = libevdev_get_id_product(dev);
    get_guid(dev, raw_guid);
    guid_to_string(raw_guid, d->guid);

    base->start = &dev_hid_start;
    base->deinit = &dev_hid_deinit;

    return 0;
}

static void handle_event(struct dev_hid *dev, struct input_event *inev) {
    union event_data *ev = event_data_new(EVENT_HID_EVENT);
    ev->hid_event.id = dev->base.id;
    ev->hid_event.type = inev->type;
    ev->hid_event.code = inev->code;
    ev->hid_event.value = inev->value;
    event_post(ev);
}

void *dev_hid_start(void *self) {
    struct dev_hid *di = (struct dev_hid *)self;
    int rc = 1;
    do {
        struct input_event ev;
        rc = libevdev_next_event(di->dev, LIBEVDEV_READ_FLAG_NORMAL | LIBEVDEV_READ_FLAG_BLOCKING, &ev);

        if (rc == LIBEVDEV_READ_STATUS_SYNC) {
            // dropped...
            while (rc == LIBEVDEV_READ_STATUS_SYNC) {
                rc = libevdev_next_event(di->dev, LIBEVDEV_READ_FLAG_SYNC, &ev);
            }
            // re-synced...
        } else if (rc == LIBEVDEV_READ_STATUS_SUCCESS) {
            // filter out sync and msc events
            if (!((ev.type == EV_SYN) || (ev.type == EV_MSC))) {
                handle_event(di, &ev);
            }
        }
    } while (rc == LIBEVDEV_READ_STATUS_SYNC || rc == LIBEVDEV_READ_STATUS_SUCCESS || rc == -EAGAIN);
    return NULL;
}

void dev_hid_deinit(void *self) {
    struct dev_hid *di = (struct dev_hid *)self;
#ifdef NORNS_LINUX_PC
    {
        std::lock_guard<std::mutex> g(window_keyboard_lock);
        if (window_keyboard == di) {
            window_keyboard = NULL;
        }
    }
#endif
    for (int i = 0; i < di->num_types; i++) {
        TEST_NULL_AND_FREE(di->codes[i]);
    }
    TEST_NULL_AND_FREE(di->codes);
    TEST_NULL_AND_FREE(di->num_codes);
    TEST_NULL_AND_FREE(di->types);
}
