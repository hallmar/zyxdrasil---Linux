// the window's keyboard (next/src/window/keymap.c): what reaches norns for each key.
// built and run by next/tests/run.sh

#include <linux/input-event-codes.h>
#include <stdio.h>
#include <string.h>

#include "keymap.h"

// what the keymap sent, as text: "K1:1 E2:-1 kb30:1 ..."
static char sent[1024];

static void add(const char *s) {
    if (sent[0]) strncat(sent, " ", sizeof sent - strlen(sent) - 1);
    strncat(sent, s, sizeof sent - strlen(sent) - 1);
}
static void on_key(int n, int z) {
    char b[16];
    snprintf(b, sizeof b, "K%d:%d", n, z);
    add(b);
}
static void on_enc(int n, int d) {
    char b[16];
    snprintf(b, sizeof b, "E%d:%d", n, d);
    add(b);
}
static void on_keyboard(int code, int value) {
    char b[16];
    snprintf(b, sizeof b, "kb%d:%d", code, value);
    add(b);
}
static const window_events_t ev = {.key = on_key, .enc = on_enc, .keyboard = on_keyboard, .close = NULL};

static int fails = 0;
static void expect(const char *what, const char *want) {
    if (strcmp(sent, want) != 0) {
        printf("FAIL %s: got \"%s\", want \"%s\"\n", what, sent, want);
        fails++;
    }
    sent[0] = '\0';
}

static keymap_t k;
static void down(SDL_Scancode sc, bool alt) { keymap_key(&k, sc, true, false, alt, &ev); }
static void held(SDL_Scancode sc, bool alt) { keymap_key(&k, sc, true, true, alt, &ev); }
static void up(SDL_Scancode sc, bool alt) { keymap_key(&k, sc, false, false, alt, &ev); }

int main(void) {
    keymap_init(&k);

    // typing goes to norns' keyboard, with linux key codes
    down(SDL_SCANCODE_A, false);
    held(SDL_SCANCODE_A, false);
    up(SDL_SCANCODE_A, false);
    expect("a", "kb30:1 kb30:2 kb30:0");
    down(SDL_SCANCODE_RETURN, false);
    up(SDL_SCANCODE_RETURN, false);
    expect("enter", "kb28:1 kb28:0");
    down(SDL_SCANCODE_LALT, false);
    up(SDL_SCANCODE_LALT, true);
    expect("alt itself", "kb56:1 kb56:0");

    // Alt + 1 2 3: K1 K2 K3, nothing to the keyboard
    down(SDL_SCANCODE_1, true);
    up(SDL_SCANCODE_1, true);
    down(SDL_SCANCODE_3, true);
    held(SDL_SCANCODE_3, true);
    up(SDL_SCANCODE_3, true);
    expect("alt+1, alt+3", "K1:1 K1:0 K3:1 K3:0");

    // a K key let go after Alt: still K's release, never the keyboard's
    down(SDL_SCANCODE_2, true);
    up(SDL_SCANCODE_2, false);
    expect("alt+2, alt up first", "K2:1 K2:0");

    // Alt + Q W / A S / Z X: the encoders, turning on while held
    down(SDL_SCANCODE_Q, true);
    held(SDL_SCANCODE_Q, true);
    up(SDL_SCANCODE_Q, true);
    down(SDL_SCANCODE_S, true);
    up(SDL_SCANCODE_S, true);
    down(SDL_SCANCODE_X, true);
    up(SDL_SCANCODE_X, true);
    expect("encoders", "E1:-1 E1:-1 E2:1 E3:1");

    // a letter typed with Alt that is no K or E key goes to the keyboard
    down(SDL_SCANCODE_P, true);
    up(SDL_SCANCODE_P, true);
    expect("alt+p", "kb25:1 kb25:0");

    // the window loses the keyboard: what is held goes up, once
    down(SDL_SCANCODE_B, false);
    down(SDL_SCANCODE_1, true);
    keymap_release_all(&k, &ev);
    up(SDL_SCANCODE_B, false);
    up(SDL_SCANCODE_1, true);
    expect("focus lost", "kb48:1 K1:1 kb48:0 K1:0");

    // a down without its up (missed): the first is let go before the second
    down(SDL_SCANCODE_C, false);
    down(SDL_SCANCODE_C, false);
    up(SDL_SCANCODE_C, false);
    expect("down twice", "kb46:1 kb46:0 kb46:1 kb46:0");

    // the table: a few by their linux name
    struct {
        SDL_Scancode sc;
        int code;
    } t[] = {{SDL_SCANCODE_ESCAPE, KEY_ESC},       {SDL_SCANCODE_F5, KEY_F5},
             {SDL_SCANCODE_LEFTBRACKET, KEY_LEFTBRACE}, {SDL_SCANCODE_KP_ENTER, KEY_KPENTER},
             {SDL_SCANCODE_RALT, KEY_RIGHTALT},    {SDL_SCANCODE_UP, KEY_UP},
             {SDL_SCANCODE_0, KEY_0},              {SDL_SCANCODE_NONUSBACKSLASH, KEY_102ND}};
    for (size_t i = 0; i < sizeof t / sizeof t[0]; i++) {
        if (keymap_linux_code(t[i].sc) != t[i].code) {
            printf("FAIL code of scancode %d: %d, want %d\n", t[i].sc, keymap_linux_code(t[i].sc), t[i].code);
            fails++;
        }
    }
    if (keymap_linux_code(SDL_SCANCODE_UNKNOWN) != 0 || keymap_linux_code((SDL_Scancode)-1) != 0 ||
        keymap_linux_code(SDL_NUM_SCANCODES) != 0) {
        printf("FAIL unknown keys\n");
        fails++;
    }
    // a key with no code sends nothing
    down(SDL_SCANCODE_UNKNOWN, false);
    up(SDL_SCANCODE_UNKNOWN, false);
    expect("unknown key", "");

    printf(fails ? "keymap: %d failed\n" : "keymap: ok\n", fails);
    return fails != 0;
}
