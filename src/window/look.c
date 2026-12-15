// the window's look: see look.h.

#include "look.h"

#include <stdio.h>
#include <string.h>

static const palette_t palettes[COLORS] = {
    [COLOR_WHITE] = {
        .name = "white",
        .ink = {0.90, 0.91, 0.93},
        .back = {0.045, 0.045, 0.05},
        .glass = {0.016, 0.016, 0.02},
        .on = {0.90, 0.91, 0.93},
        .faint = 0.40,
    },
    [COLOR_ORANGE] = {
        .name = "orange",
        .ink = {1.00, 0.69, 0.18},
        .back = {0.045, 0.038, 0.03},
        .glass = {0.024, 0.016, 0.008},
        .on = {1.00, 0.69, 0.18},
        .faint = 0.38,
    },
    [COLOR_GREEN] = {
        .name = "green",
        .ink = {0.33, 1.00, 0.55},
        .back = {0.035, 0.045, 0.04},
        .glass = {0.012, 0.024, 0.016},
        .on = {0.33, 1.00, 0.55},
        .faint = 0.38,
    },
    [COLOR_BLUE] = {
        .name = "blue",
        .ink = {0.38, 0.72, 1.00},
        .back = {0.03, 0.04, 0.055},
        .glass = {0.008, 0.016, 0.03},
        .on = {0.38, 0.72, 1.00},
        .faint = 0.40,
    },
};

look_t look_default(void) {
    return (look_t){.color = COLOR_WHITE};
}

look_t look_valid(look_t l) {
    if (l.color < 0 || l.color >= COLORS) {
        l.color = COLOR_WHITE;
    }
    return l;
}

const palette_t *look_palette(int color) {
    return &palettes[look_valid((look_t){.color = color}).color];
}

const char *look_color_name(int color) {
    return look_palette(color)->name;
}

int look_color_find(const char *name) {
    for (int c = 0; name != NULL && c < COLORS; c++) {
        if (strcmp(palettes[c].name, name) == 0) {
            return c;
        }
    }
    return -1;
}

void look_write(look_t l, char *text, size_t size) {
    snprintf(text, size, "color %s\n", look_color_name(look_valid(l).color));
}

look_t look_read(const char *text) {
    look_t l = look_default();
    if (text == NULL) {
        return l;
    }
    // word pairs: a name, then its value
    char name[16], value[16];
    int used;
    bool norns = false; // a .look from before: NORNS, whatever its palette
    while (sscanf(text, " %15s %15s%n", name, value, &used) == 2) {
        text += used;
        if (strcmp(name, "color") == 0) {
            int c = look_color_find(value);
            if (c >= 0) {
                l.color = c;
            }
        } else if (strcmp(name, "look") == 0) {
            norns = strcmp(value, "norns") == 0;
        } else if (strcmp(name, "palette") == 0) {
            l.color = strcmp(value, "amber") == 0 ? COLOR_ORANGE : strcmp(value, "green") == 0 ? COLOR_GREEN : COLOR_WHITE;
        }
    }
    if (norns) {
        l.color = COLOR_WHITE;
    }
    return l;
}

look_t look_next(look_t l) {
    l = look_valid(l);
    l.color = (l.color + 1) % COLORS;
    return l;
}
