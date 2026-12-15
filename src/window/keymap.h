// the computer's keyboard in Zyxdrasil's window: what each key does.
//
// Zyxdrasil is played from the keyboard (it's a tracker), so keys go to norns' keyboard
// (lua/core/keyboard.lua), as a USB keyboard's would on a norns. norns' keys and encoders
// are on Left Alt:
//   Alt + 1 2 3              K1 K2 K3
//   Alt + Enter, Space       K3
//   Alt + Backspace          K2
//   Alt + Q W                E1 down / up
//   Alt + A S, up / down     E2 down / up
//   Alt + Z X, left / right  E3 down / up
//   Shift with an encoder    5 steps at once
//   Alt + Esc                norns mode on or off: the keys above without Alt, and Esc is K2
// Alt itself still reaches the keyboard. Right Alt is left alone: some layouts type
// characters with it (AltGr; on an Icelandic keyboard, @ is AltGr + Q).

#pragma once

#include <stdbool.h>
#include <stdint.h>

#include <SDL2/SDL_scancode.h>

#include "window.h"

#ifdef __cplusplus
extern "C" {
#endif

#define KEYMAP_SHIFT_STEPS 5

typedef struct {
    // what each key held down was taken as (keymap.c), so its release goes the same way
    uint8_t held[SDL_NUM_SCANCODES];
    bool norns_mode;
} keymap_t;

// the modifiers held with a key
typedef struct {
    bool alt;   // Left Alt
    bool shift; // either Shift
} keymods_t;

void keymap_init(keymap_t *k);

// a key went down (down true; repeat true when it is the keyboard's auto-repeat) or up.
// true when it switched norns mode (keymap_norns_mode says which)
bool keymap_key(keymap_t *k, SDL_Scancode sc, bool down, bool repeat, keymods_t mods, const window_events_t *ev);

bool keymap_norns_mode(const keymap_t *k);

// every key still held goes up (the window lost the keyboard: nothing stays stuck)
void keymap_release_all(keymap_t *k, const window_events_t *ev);

// the linux input code (KEY_*) for a key, 0 for none
int keymap_linux_code(SDL_Scancode sc);

#ifdef __cplusplus
}
#endif
