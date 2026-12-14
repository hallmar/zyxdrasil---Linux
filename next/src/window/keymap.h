// the computer's keyboard in Zyxdrasil's window: what each key does.
//
// Zyxdrasil is played from the keyboard (it's a tracker), so keys go to norns' keyboard
// (lua/core/keyboard.lua), as a USB keyboard's would on a norns. The norns keys and
// encoders are on Left Alt:
//   Alt + 1 2 3          K1 K2 K3
//   Alt + Q W            E1 down / up
//   Alt + A S            E2 down / up
//   Alt + Z X            E3 down / up
// Alt itself still reaches the keyboard. Right Alt is left alone: some layouts type
// characters with it (AltGr).

#pragma once

#include <stdbool.h>
#include <stdint.h>

#include <SDL2/SDL_scancode.h>

#include "window.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    // what each key held down was taken as (keymap.c), so its release goes the same way
    uint8_t held[SDL_NUM_SCANCODES];
} keymap_t;

void keymap_init(keymap_t *k);

// a key went down (down true; repeat true when it is the keyboard's auto-repeat) or up.
// alt: Left Alt is held
void keymap_key(keymap_t *k, SDL_Scancode sc, bool down, bool repeat, bool alt, const window_events_t *ev);

// every key still held goes up (the window lost the keyboard: nothing stays stuck)
void keymap_release_all(keymap_t *k, const window_events_t *ev);

// the linux input code (KEY_*) for a key, 0 for none
int keymap_linux_code(SDL_Scancode sc);

#ifdef __cplusplus
}
#endif
