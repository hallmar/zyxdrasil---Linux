/*
 * linux_menu.c
 *
 * the menu bar functions the window (sdl_bridge.cc) calls (mac_menu.h, a macOS name kept),
 * for a window that has no menu bar here: what it does through them is reached from the
 * window itself (its buttons, F10, the MIC button), or is left out (the import panel).
 * updates: a new package (.deb) brings both the framework and the Zyxdrasil script.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <SDL2/SDL.h>

#include "platform/linux/mac_menu.h"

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

void mac_menu_set_screen_only(int on) {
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
