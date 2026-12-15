// the window's look: see look.h.

#include "look.h"

#include <stdio.h>
#include <string.h>

static const palette_t palettes[PALETTES] = {
    [PALETTE_GREEN] = {
        .name = "green",
        .ink = {0.33, 1.00, 0.55},
        .back = {0.035, 0.045, 0.04},
        .glass = {0.012, 0.024, 0.016},
        .on = {0.33, 1.00, 0.55},
        .faint = 0.38,
    },
    [PALETTE_AMBER] = {
        .name = "amber",
        .ink = {1.00, 0.69, 0.18},
        .back = {0.045, 0.038, 0.03},
        .glass = {0.024, 0.016, 0.008},
        .on = {1.00, 0.69, 0.18},
        .faint = 0.38,
    },
    [PALETTE_MODERN] = {
        .name = "modern",
        .ink = {0.84, 0.86, 0.83},
        .back = {0.06, 0.065, 0.075},
        .glass = {0.035, 0.04, 0.05},
        .on = {0.45, 0.85, 0.55},
        .faint = 0.42,
        .grid = true,
    },
};

look_t look_default(void) {
    return (look_t){.term = false, .palette = PALETTE_GREEN, .glow = true};
}

look_t look_valid(look_t l) {
    if (l.palette < 0 || l.palette >= PALETTES) {
        l.palette = PALETTE_GREEN;
    }
    return l;
}

const palette_t *look_palette(int palette) {
    return &palettes[look_valid((look_t){.palette = palette}).palette];
}

const char *look_palette_name(int palette) {
    return look_palette(palette)->name;
}

int look_palette_find(const char *name) {
    for (int p = 0; name != NULL && p < PALETTES; p++) {
        if (strcmp(palettes[p].name, name) == 0) {
            return p;
        }
    }
    return -1;
}

void look_write(look_t l, char *text, size_t size) {
    l = look_valid(l);
    snprintf(text, size, "look %s palette %s glow %d\n", l.term ? "term" : "norns", palettes[l.palette].name,
             l.glow ? 1 : 0);
}

look_t look_read(const char *text) {
    look_t l = look_default();
    if (text == NULL) {
        return l;
    }
    // word pairs: a name, then its value
    char name[16], value[16];
    int used;
    while (sscanf(text, " %15s %15s%n", name, value, &used) == 2) {
        text += used;
        if (strcmp(name, "look") == 0) {
            if (strcmp(value, "term") == 0) {
                l.term = true;
            } else if (strcmp(value, "norns") == 0) {
                l.term = false;
            }
        } else if (strcmp(name, "palette") == 0) {
            int p = look_palette_find(value);
            if (p >= 0) {
                l.palette = p;
            }
        } else if (strcmp(name, "glow") == 0) {
            if (strcmp(value, "1") == 0) {
                l.glow = true;
            } else if (strcmp(value, "0") == 0) {
                l.glow = false;
            }
        }
    }
    return l;
}

look_t look_next(look_t l, bool to_term) {
    l = look_valid(l);
    if (!to_term) {
        l.term = false;
    } else if (!l.term) {
        l.term = true;
    } else {
        l.palette = (l.palette + 1) % PALETTES;
    }
    return l;
}
