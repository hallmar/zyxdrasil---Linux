/*
 * rack_crash.c: see rack_crash.h. Plain text in, a decision out: linux/tests/rack_crash_test.c
 * tests it without a sound server.
 */

#include "rack_crash.h"

#include <stdio.h>
#include <string.h>

// the first line of s, split at tabs into up to n fields (copied into f, each size long)
static int split(const char *s, char f[][4096], int n) {
    int k = 0;
    size_t len = 0;
    f[0][0] = '\0';
    for (; *s && *s != '\n'; s++) {
        if (*s == '\t') {
            if (++k >= n) {
                return n;
            }
            f[k][0] = '\0';
            len = 0;
        } else if (len + 1 < 4096) {
            f[k][len++] = *s;
            f[k][len] = '\0';
        }
    }
    return k + 1;
}

// src into dst, cut to fit
static void copy(char *dst, size_t size, const char *src) {
    size_t n = strlen(src);
    if (n >= size) {
        n = size - 1;
    }
    memcpy(dst, src, n);
    dst[n] = '\0';
}

// "/home/me/.clap/Osirus.clap" -> "Osirus"; the id when there is no path
static void name_of(const char *path, const char *id, char *out, size_t size) {
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    if (base[0] == '\0') {
        snprintf(out, size, "%s", id[0] ? id : "the plugin");
        return;
    }
    int len = (int)strlen(base);
    if (len > 5 && strcmp(base + len - 5, ".clap") == 0) {
        len -= 5;
    }
    snprintf(out, size, "%.*s", len, base);
}

void rack_restore(const char *running, const char *current, rack_restore_t *out) {
    memset(out, 0, sizeof *out);
    static char f[3][4096];
    if (current != NULL && split(current, f, 2) == 2 && f[0][0] && f[1][0]) {
        copy(out->current_path, sizeof out->current_path, f[0]);
        copy(out->current_id, sizeof out->current_id, f[1]);
    }
    bool have_current = out->current_path[0] != '\0';
    if (running == NULL || running[0] == '\0' || running[0] == '\n') {
        out->load = have_current;
        return;
    }

    char what[16], path[4096], id[256];
    if (split(running, f, 3) == 3) {
        copy(what, sizeof what, f[0]);
        copy(path, sizeof path, f[1]);
        copy(id, sizeof id, f[2]);
    } else {
        // from before: the id of the plugin that was playing, which is the current one
        snprintf(what, sizeof what, "playing");
        copy(path, sizeof path, have_current ? out->current_path : "");
        copy(id, sizeof id, f[0]);
    }

    char name[256];
    name_of(path, id, name, sizeof name);
    const char *when = strcmp(what, "loading") == 0   ? " while loading"
                       : strcmp(what, "closing") == 0 ? " while closing"
                                                      : "";
    if (when[0]) {
        snprintf(out->error, sizeof out->error, "%s crashed%s", name, when);
    } else {
        snprintf(out->error, sizeof out->error, "%s crashed: pick again", name);
    }

    // the same plugin (by path, or by id when a path is missing) is not loaded again
    bool same = have_current && ((path[0] && strcmp(path, out->current_path) == 0) ||
                                 (!path[0] && strcmp(id, out->current_id) == 0));
    out->load = have_current && !same;
    out->forget = same;
    char again[300] = "";
    if (out->load) {
        char cur[256];
        name_of(out->current_path, out->current_id, cur, sizeof cur);
        snprintf(again, sizeof again, "; %s, the one before, loaded again", cur);
    }
    snprintf(out->log, sizeof out->log, "%s (%s) took the plugin host down%s; not loaded again%s",
             path[0] ? path : id, name, when, again);
}
