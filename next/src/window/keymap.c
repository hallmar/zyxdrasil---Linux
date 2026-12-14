// the computer's keyboard in Zyxdrasil's window: see keymap.h.

#include "keymap.h"

#include <linux/input-event-codes.h>
#include <string.h>

// SDL names a key by its place on a USB keyboard; norns' keyboard.lua by its linux input
// code, as the kernel reports a USB keyboard. one per key a script can see.
static const uint16_t linux_codes[SDL_NUM_SCANCODES] = {
    [SDL_SCANCODE_A] = KEY_A, [SDL_SCANCODE_B] = KEY_B, [SDL_SCANCODE_C] = KEY_C,
    [SDL_SCANCODE_D] = KEY_D, [SDL_SCANCODE_E] = KEY_E, [SDL_SCANCODE_F] = KEY_F,
    [SDL_SCANCODE_G] = KEY_G, [SDL_SCANCODE_H] = KEY_H, [SDL_SCANCODE_I] = KEY_I,
    [SDL_SCANCODE_J] = KEY_J, [SDL_SCANCODE_K] = KEY_K, [SDL_SCANCODE_L] = KEY_L,
    [SDL_SCANCODE_M] = KEY_M, [SDL_SCANCODE_N] = KEY_N, [SDL_SCANCODE_O] = KEY_O,
    [SDL_SCANCODE_P] = KEY_P, [SDL_SCANCODE_Q] = KEY_Q, [SDL_SCANCODE_R] = KEY_R,
    [SDL_SCANCODE_S] = KEY_S, [SDL_SCANCODE_T] = KEY_T, [SDL_SCANCODE_U] = KEY_U,
    [SDL_SCANCODE_V] = KEY_V, [SDL_SCANCODE_W] = KEY_W, [SDL_SCANCODE_X] = KEY_X,
    [SDL_SCANCODE_Y] = KEY_Y, [SDL_SCANCODE_Z] = KEY_Z,

    [SDL_SCANCODE_1] = KEY_1, [SDL_SCANCODE_2] = KEY_2, [SDL_SCANCODE_3] = KEY_3,
    [SDL_SCANCODE_4] = KEY_4, [SDL_SCANCODE_5] = KEY_5, [SDL_SCANCODE_6] = KEY_6,
    [SDL_SCANCODE_7] = KEY_7, [SDL_SCANCODE_8] = KEY_8, [SDL_SCANCODE_9] = KEY_9,
    [SDL_SCANCODE_0] = KEY_0,

    [SDL_SCANCODE_RETURN] = KEY_ENTER,
    [SDL_SCANCODE_ESCAPE] = KEY_ESC,
    [SDL_SCANCODE_BACKSPACE] = KEY_BACKSPACE,
    [SDL_SCANCODE_TAB] = KEY_TAB,
    [SDL_SCANCODE_SPACE] = KEY_SPACE,
    [SDL_SCANCODE_MINUS] = KEY_MINUS,
    [SDL_SCANCODE_EQUALS] = KEY_EQUAL,
    [SDL_SCANCODE_LEFTBRACKET] = KEY_LEFTBRACE,
    [SDL_SCANCODE_RIGHTBRACKET] = KEY_RIGHTBRACE,
    [SDL_SCANCODE_BACKSLASH] = KEY_BACKSLASH,
    [SDL_SCANCODE_NONUSHASH] = KEY_BACKSLASH, // the kernel reports both as one key
    [SDL_SCANCODE_SEMICOLON] = KEY_SEMICOLON,
    [SDL_SCANCODE_APOSTROPHE] = KEY_APOSTROPHE,
    [SDL_SCANCODE_GRAVE] = KEY_GRAVE,
    [SDL_SCANCODE_COMMA] = KEY_COMMA,
    [SDL_SCANCODE_PERIOD] = KEY_DOT,
    [SDL_SCANCODE_SLASH] = KEY_SLASH,
    [SDL_SCANCODE_NONUSBACKSLASH] = KEY_102ND,
    [SDL_SCANCODE_CAPSLOCK] = KEY_CAPSLOCK,

    [SDL_SCANCODE_F1] = KEY_F1, [SDL_SCANCODE_F2] = KEY_F2, [SDL_SCANCODE_F3] = KEY_F3,
    [SDL_SCANCODE_F4] = KEY_F4, [SDL_SCANCODE_F5] = KEY_F5, [SDL_SCANCODE_F6] = KEY_F6,
    [SDL_SCANCODE_F7] = KEY_F7, [SDL_SCANCODE_F8] = KEY_F8, [SDL_SCANCODE_F9] = KEY_F9,
    [SDL_SCANCODE_F10] = KEY_F10, [SDL_SCANCODE_F11] = KEY_F11, [SDL_SCANCODE_F12] = KEY_F12,

    [SDL_SCANCODE_PRINTSCREEN] = KEY_SYSRQ,
    [SDL_SCANCODE_SCROLLLOCK] = KEY_SCROLLLOCK,
    [SDL_SCANCODE_PAUSE] = KEY_PAUSE,
    [SDL_SCANCODE_INSERT] = KEY_INSERT,
    [SDL_SCANCODE_HOME] = KEY_HOME,
    [SDL_SCANCODE_PAGEUP] = KEY_PAGEUP,
    [SDL_SCANCODE_DELETE] = KEY_DELETE,
    [SDL_SCANCODE_END] = KEY_END,
    [SDL_SCANCODE_PAGEDOWN] = KEY_PAGEDOWN,
    [SDL_SCANCODE_RIGHT] = KEY_RIGHT,
    [SDL_SCANCODE_LEFT] = KEY_LEFT,
    [SDL_SCANCODE_DOWN] = KEY_DOWN,
    [SDL_SCANCODE_UP] = KEY_UP,

    [SDL_SCANCODE_NUMLOCKCLEAR] = KEY_NUMLOCK,
    [SDL_SCANCODE_KP_DIVIDE] = KEY_KPSLASH,
    [SDL_SCANCODE_KP_MULTIPLY] = KEY_KPASTERISK,
    [SDL_SCANCODE_KP_MINUS] = KEY_KPMINUS,
    [SDL_SCANCODE_KP_PLUS] = KEY_KPPLUS,
    [SDL_SCANCODE_KP_ENTER] = KEY_KPENTER,
    [SDL_SCANCODE_KP_1] = KEY_KP1, [SDL_SCANCODE_KP_2] = KEY_KP2, [SDL_SCANCODE_KP_3] = KEY_KP3,
    [SDL_SCANCODE_KP_4] = KEY_KP4, [SDL_SCANCODE_KP_5] = KEY_KP5, [SDL_SCANCODE_KP_6] = KEY_KP6,
    [SDL_SCANCODE_KP_7] = KEY_KP7, [SDL_SCANCODE_KP_8] = KEY_KP8, [SDL_SCANCODE_KP_9] = KEY_KP9,
    [SDL_SCANCODE_KP_0] = KEY_KP0,
    [SDL_SCANCODE_KP_PERIOD] = KEY_KPDOT,
    [SDL_SCANCODE_KP_EQUALS] = KEY_KPEQUAL,
    [SDL_SCANCODE_APPLICATION] = KEY_COMPOSE,

    [SDL_SCANCODE_LCTRL] = KEY_LEFTCTRL,
    [SDL_SCANCODE_LSHIFT] = KEY_LEFTSHIFT,
    [SDL_SCANCODE_LALT] = KEY_LEFTALT,
    [SDL_SCANCODE_LGUI] = KEY_LEFTMETA,
    [SDL_SCANCODE_RCTRL] = KEY_RIGHTCTRL,
    [SDL_SCANCODE_RSHIFT] = KEY_RIGHTSHIFT,
    [SDL_SCANCODE_RALT] = KEY_RIGHTALT,
    [SDL_SCANCODE_RGUI] = KEY_RIGHTMETA,
};

// what a held key was taken as
enum {
    HELD_NONE = 0,
    HELD_KEYBOARD, // sent to norns' keyboard
    HELD_K1,       // K1, K2, K3: HELD_K1 + 0..2
    HELD_K2,
    HELD_K3,
    HELD_ENC, // turned an encoder (nothing to release)
};

int keymap_linux_code(SDL_Scancode sc) {
    if ((int)sc < 0 || sc >= SDL_NUM_SCANCODES) {
        return 0;
    }
    return linux_codes[sc];
}

void keymap_init(keymap_t *k) {
    memset(k, 0, sizeof *k);
}

// Alt + this key turns an encoder: n 1..3, delta -1 / +1. false for any other key
static bool alt_enc(SDL_Scancode sc, int *n, int *delta) {
    switch (sc) {
    case SDL_SCANCODE_Q: *n = 1; *delta = -1; return true;
    case SDL_SCANCODE_W: *n = 1; *delta = 1; return true;
    case SDL_SCANCODE_A: *n = 2; *delta = -1; return true;
    case SDL_SCANCODE_S: *n = 2; *delta = 1; return true;
    case SDL_SCANCODE_Z: *n = 3; *delta = -1; return true;
    case SDL_SCANCODE_X: *n = 3; *delta = 1; return true;
    default: return false;
    }
}

// Alt + this key is K n (1..3), 0 for any other key
static int alt_key(SDL_Scancode sc) {
    switch (sc) {
    case SDL_SCANCODE_1: return 1;
    case SDL_SCANCODE_2: return 2;
    case SDL_SCANCODE_3: return 3;
    default: return 0;
    }
}

static void release(keymap_t *k, SDL_Scancode sc, const window_events_t *ev) {
    uint8_t held = k->held[sc];
    k->held[sc] = HELD_NONE;
    if (held == HELD_KEYBOARD) {
        ev->keyboard(linux_codes[sc], 0);
    } else if (held >= HELD_K1 && held <= HELD_K3) {
        ev->key(held - HELD_K1 + 1, 0);
    }
}

void keymap_key(keymap_t *k, SDL_Scancode sc, bool down, bool repeat, bool alt, const window_events_t *ev) {
    if ((int)sc < 0 || sc >= SDL_NUM_SCANCODES) {
        return;
    }
    if (!down) {
        release(k, sc, ev);
        return;
    }

    int n, delta;
    if (repeat) {
        // a held key repeats the way it went down: an encoder keeps turning, a key for the
        // keyboard repeats there, a K key stays held
        switch (k->held[sc]) {
        case HELD_KEYBOARD:
            ev->keyboard(linux_codes[sc], 2);
            break;
        case HELD_ENC:
            if (alt_enc(sc, &n, &delta)) {
                ev->enc(n, delta);
            }
            break;
        default:
            break;
        }
        return;
    }

    if (k->held[sc] != HELD_NONE) {
        // down twice without an up between (the window missed it): let go first
        release(k, sc, ev);
    }
    if (alt && (n = alt_key(sc)) != 0) {
        k->held[sc] = (uint8_t)(HELD_K1 + n - 1);
        ev->key(n, 1);
    } else if (alt && alt_enc(sc, &n, &delta)) {
        k->held[sc] = HELD_ENC;
        ev->enc(n, delta);
    } else if (linux_codes[sc] != 0) {
        k->held[sc] = HELD_KEYBOARD;
        ev->keyboard(linux_codes[sc], 1);
    }
}

void keymap_release_all(keymap_t *k, const window_events_t *ev) {
    for (int sc = 0; sc < SDL_NUM_SCANCODES; sc++) {
        if (k->held[sc] != HELD_NONE) {
            release(k, (SDL_Scancode)sc, ev);
        }
    }
}
