/*
 * rack_crash.h: what the plugin host (src/rack/plugin_rack.c) does at its start after a
 * plugin took it down. <rack>/running names the plugin the host had in hand and what it was
 * doing with it ("loading", "playing" or "closing", a tab, its path, a tab, its id); it is
 * removed when the host is done with the plugin, so it is still there only after a crash.
 * <rack>/current is the plugin of last time ("<path>\t<id>").
 *
 * The plugin that crashed is never loaded again by itself (it is picked again in SYSTEM >
 * PLUGIN): when it is the plugin of last time, that is forgotten, so a later start doesn't
 * load it either. The plugin of last time is loaded when it is another one: a plugin that
 * crashes while it loads leaves the one before it playing.
 */

#pragma once

#include <stdbool.h>

typedef struct {
    bool load;       // load the plugin of last time (current_path, current_id)
    bool forget;     // it crashed: remove <rack>/current
    char current_path[4096];
    char current_id[256];
    char error[512]; // for the window and SYSTEM > PLUGIN; empty: no crash
    char log[4800];  // for plugin_rack.log; empty: no crash
} rack_restore_t;

// running, current: the files' text, or NULL when there is none
void rack_restore(const char *running, const char *current, rack_restore_t *out);
