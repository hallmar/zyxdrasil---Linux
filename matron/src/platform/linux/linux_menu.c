/*
 * linux_menu.c
 *
 * the menu bar functions of Verdandi's macOS window (mac_menu.h, mac_update.h, names kept)
 * for the window (sdl_bridge.cc), which has no menu bar here: what the window does through
 * them is reached from the window itself (its buttons, F10, the MIC button), or is left out
 * (import panel, updates: the package manager updates Skuld).
 *
 * the look (device or flat) is kept in <norns home>/.skin-style ("flat").
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <SDL2/SDL.h>

#include "platform/linux/mac_menu.h"
#include "platform/linux/mac_update.h"

static void skin_path(char *buf, size_t n) {
    const char *home = getenv("HOME");
    snprintf(buf, n, "%s/.skin-style", home != NULL ? home : ".");
}

void mac_menu_install(void (*on_item)(int id), void (*on_import)(const char *path, int mode),
                      void (*on_note)(const char *text),
                      void (*on_input)(const char *mode, const char *bundle, const char *name)) {
    (void)on_item;
    (void)on_import;
    (void)on_note;
    (void)on_input;
}

void mac_menu_set_input(int input) {
    (void)input;
}

void mac_set_app_name(const char *name) {
    (void)name;
}

int mac_menu_saved_skin(void) {
    char path[1024];
    skin_path(path, sizeof path);
    FILE *f = fopen(path, "r");
    if (f == NULL) {
        return MAC_SKIN_DEVICE;
    }
    char word[16] = "";
    int got = fscanf(f, "%15s", word);
    fclose(f);
    return got == 1 && strcmp(word, "flat") == 0 ? MAC_SKIN_FLAT : MAC_SKIN_DEVICE;
}

void mac_menu_set_skin(int skin) {
    char path[1024];
    skin_path(path, sizeof path);
    if (skin == MAC_SKIN_FLAT) {
        FILE *f = fopen(path, "w");
        if (f != NULL) {
            fputs("flat\n", f);
            fclose(f);
        }
    } else {
        unlink(path);
    }
}

void mac_menu_set_screen_only(int on) {
    (void)on;
}

void mac_menu_set_recording(int on) {
    (void)on;
}

void mac_menu_choose_import(void) {
}

// Alt is linux's Option: held while dropping a file, it is copied instead of linked
int mac_option_held(void) {
    return (SDL_GetModState() & KMOD_ALT) != 0;
}

void mac_drop_adopt_windows(void) {
}

// lua's fileselect is norns' own browser on linux (weaver.cc does not offer choose_file)
void mac_menu_choose_file(const char *dir, const char *dust, void (*done)(const char *path)) {
    (void)dir;
    (void)dust;
    (void)done;
}

void mac_menu_choose_file_close(void) {
}

void mac_update_install(void) {
}
