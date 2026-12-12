/*
 * monome_serial.c
 *
 * libmonome's monome_platform_get_dev_serial, in norns itself (linux pc). libmonome on linux
 * asks udev for a tty's serial number (ID_SERIAL_SHORT); the virtual grid and arc of the
 * window (platform/linux/vgrid_device.h) are pseudo terminals, which udev knows nothing of,
 * so libmonome would not open them. this does the same udev lookup, and for those reads the
 * serial from the link's name, /tmp/nornsgrid.../grid-m<digits> or arc-m<digits> (as
 * libmonome on macOS reads every device's).
 *
 * libmonome calls the function through its PLT, so the one exported by the norns binary
 * (norns/wscript: --export-dynamic-symbol) is used in its place. the result is freed by
 * libmonome (free).
 */

#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include <libudev.h>

__attribute__((visibility("default"))) char *monome_platform_get_dev_serial(const char *device) {
    struct stat st;
    if (device == NULL || stat(device, &st) != 0 || !S_ISCHR(st.st_mode)) {
        return NULL;
    }
    char *serial = NULL;
    struct udev *udev = udev_new();
    if (udev != NULL) {
        struct udev_device *dev = udev_device_new_from_devnum(udev, 'c', st.st_rdev);
        if (dev != NULL) {
            const char *s = udev_device_get_property_value(dev, "ID_SERIAL_SHORT");
            if (s != NULL) {
                serial = strdup(s);
            }
            udev_device_unref(dev);
        }
        udev_unref(udev);
    }
    if (serial != NULL) {
        return serial;
    }
    // the window's virtual grid / arc
    const char *base = strrchr(device, '/');
    base = base != NULL ? base + 1 : device;
    if (strncmp(base, "grid-", 5) == 0) {
        return strdup(base + 5);
    }
    if (strncmp(base, "arc-", 4) == 0) {
        return strdup(base + 4);
    }
    return NULL;
}
