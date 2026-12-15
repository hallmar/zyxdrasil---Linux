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

// what a held key was taken as, so it is let go the same way whatever the modifiers are
// by then
enum {
    HELD_NONE = 0,
    HELD_KEYBOARD, // sent to norns' keyboard
    HELD_K1,       // K1, K2, K3: HELD_K1 + 0..2
    HELD_K2,
    HELD_K3,
    HELD_ENC,  // turns an encoder (nothing to let go)
    HELD_MODE, // switched norns mode (nothing to let go)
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

bool keymap_norns_mode(const keymap_t *k) {
    return k->norns_mode;
}

// a norns control for this key, when norns' controls are on (Alt, or norns mode):
// *key 1..3 for K1..K3, or *enc 1..3 and *delta for E1..E3. false: no control
static bool control_for(SDL_Scancode sc, int *key, int *enc, int *delta) {
    *key = 0;
    *enc = 0;
    *delta = 0;
    switch (sc) {
    case SDL_SCANCODE_1: *key = 1; break;
    case SDL_SCANCODE_2: *key = 2; break;
    case SDL_SCANCODE_3: *key = 3; break;
    // yes and back, as on most menus
    case SDL_SCANCODE_RETURN:
    case SDL_SCANCODE_KP_ENTER:
    case SDL_SCANCODE_SPACE: *key = 3; break;
    case SDL_SCANCODE_BACKSPACE:
    case SDL_SCANCODE_ESCAPE: *key = 2; break;
    case SDL_SCANCODE_Q: *enc = 1; *delta = -1; break;
    case SDL_SCANCODE_W: *enc = 1; *delta = 1; break;
    case SDL_SCANCODE_A: *enc = 2; *delta = -1; break;
    case SDL_SCANCODE_S: *enc = 2; *delta = 1; break;
    case SDL_SCANCODE_Z: *enc = 3; *delta = -1; break;
    case SDL_SCANCODE_X: *enc = 3; *delta = 1; break;
    // the arrows: up and down through a list (E2), left and right a value (E3)
    case SDL_SCANCODE_UP: *enc = 2; *delta = -1; break;
    case SDL_SCANCODE_DOWN: *enc = 2; *delta = 1; break;
    case SDL_SCANCODE_LEFT: *enc = 3; *delta = -1; break;
    case SDL_SCANCODE_RIGHT: *enc = 3; *delta = 1; break;
    default: return false;
    }
    return true;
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

bool keymap_key(keymap_t *k, SDL_Scancode sc, bool down, bool repeat, keymods_t mods, const window_events_t *ev) {
    if ((int)sc < 0 || sc >= SDL_NUM_SCANCODES) {
        return false;
    }
    if (!down) {
        release(k, sc, ev);
        return false;
    }

    int key, enc, delta;
    int steps = mods.shift ? KEYMAP_SHIFT_STEPS : 1;
    if (repeat) {
        // a held key repeats the way it went down: an encoder keeps turning, a key for the
        // keyboard repeats there, a K key stays held
        switch (k->held[sc]) {
        case HELD_KEYBOARD:
            ev->keyboard(linux_codes[sc], 2);
            break;
        case HELD_ENC:
            if (control_for(sc, &key, &enc, &delta) && enc != 0) {
                ev->enc(enc, delta * steps);
            }
            break;
        default:
            break;
        }
        return false;
    }

    if (k->held[sc] != HELD_NONE) {
        // down twice without an up between (the window missed it): let go first
        release(k, sc, ev);
    }
    // Alt + Esc: norns mode on or off
    if (mods.alt && sc == SDL_SCANCODE_ESCAPE) {
        k->held[sc] = HELD_MODE;
        k->norns_mode = !k->norns_mode;
        return true;
    }
    if ((mods.alt || k->norns_mode) && control_for(sc, &key, &enc, &delta)) {
        if (key != 0) {
            k->held[sc] = (uint8_t)(HELD_K1 + key - 1);
            ev->key(key, 1);
        } else {
            k->held[sc] = HELD_ENC;
            ev->enc(enc, delta * steps);
        }
    } else if (linux_codes[sc] != 0) {
        k->held[sc] = HELD_KEYBOARD;
        ev->keyboard(linux_codes[sc], 1);
    }
    return false;
}

void keymap_release_all(keymap_t *k, const window_events_t *ev) {
    for (int sc = 0; sc < SDL_NUM_SCANCODES; sc++) {
        if (k->held[sc] != HELD_NONE) {
            release(k, (SDL_Scancode)sc, ev);
        }
    }
}
