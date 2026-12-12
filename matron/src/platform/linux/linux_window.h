/*
 * linux_window.h
 *
 * the computer keyboard as a norns usb keyboard, on a linux computer. the norns window is
 * the device window (platform/linux/sdl_bridge.h); keys typed into it go to
 * norns as the hid device "keyboard" (path LINUX_WINDOW_KEYBOARD_PATH, linux key codes),
 * where lua/core/keyboard.lua turns 1 2 3 / QW AS ZX into K1-3 / E1-3 when nothing else
 * wants them (NORNS_HARDWARE_KEYS=1, set by linux/zyxdrasil.sh); Alt + those keys are always
 * the hardware, Alt+Esc forces it without Alt.
 */

#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LINUX_WINDOW_KEYBOARD_PATH "sdl:keyboard"

// usage is a USB HID keyboard usage, value 1 = down, 0 = up, 2 = autorepeat
// (matron/src/device/device_hid.cc)
extern void linux_window_keyboard_event(uint16_t usage, int value);

#ifdef __cplusplus
}
#endif
