// Zyxdrasil's window: see window.h.

#include "window.h"

#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include <SDL2/SDL.h>
#include <cairo.h>

#include "arc_window.h"
#include "grid_window.h"
#include "keymap.h"
#include "layout.h"
#include "paint.h"

#define FRAME_BYTES (WINDOW_SCREEN_W * WINDOW_SCREEN_H * 4)

// the window's size at the start, in the desktop's points
#define START_W LAYOUT_W
#define START_H LAYOUT_H

// mouse travel for one step of a knob, in layout units; Shift 4 times finer, Ctrl 4 faster
#define DRAG_UNITS 5.0

// how long a message stays, unless it says
#define MESSAGE_MS 3500

// --- what other threads hand to the window's -------------------------------------------------

static struct {
    pthread_mutex_t lock;
    uint8_t frame[FRAME_BYTES]; // the newest frame
    bool frame_new;
    bool look_new;
    look_t look;
    bool message_new;
    char message[96];
    int message_ms;
    bool audio_new;
    window_audio_t audio;
    bool meter_new;
    window_meter_t meter;
    int grid_want; // the grid's window: -1 as it is, 0 closed, 1 open
    int arc_want;  // the arc's, the same
} inbox = {.lock = PTHREAD_MUTEX_INITIALIZER, .grid_want = -1, .arc_want = -1};

// the grid's and arc's windows are open, for any thread to read
static atomic_bool grid_open_now, arc_open_now;

static atomic_int look_now; // the look, packed (look_pack), for any thread to read

static int look_pack(look_t l) {
    return l.color;
}

static look_t look_unpack(int v) {
    return look_valid((look_t){.color = v});
}

// --- the window's own state (its thread only, but for the atomics) ---------------------------

static struct {
    pthread_t thread;
    atomic_bool running;
    atomic_bool stop;
    atomic_bool keys_on;

    char title[96];
    char home[1024];
    window_events_t owner; // the owner's calls
    window_events_t mine;  // the same, through the window (it shows keys and knobs move)

    // the thread's start: 0 open, -1 failed; `started` once it is known
    pthread_mutex_t start_lock;
    pthread_cond_t start_cond;
    bool started;
    int start_result;

    // SDL's event for "look in the inbox", and whether one is on its way
    Uint32 wake_event;
    atomic_bool wake_pending;

    SDL_Window *sdl;
    SDL_Renderer *renderer;
    SDL_Texture *texture;
    cairo_surface_t *canvas;
    cairo_t *cr;
    SDL_Cursor *hand, *arrow;

    layout_t layout;
    look_t look;
    panel_t panel;
    bool screen_only;       // F10
    int window_w, window_h; // the window's size before F10, in points
    uint8_t shown[FRAME_BYTES];

    char message[96];
    Uint32 message_until; // SDL ticks; 0 for no message

    // what to draw again: all of it, the column, and a part of the screen (empty: none)
    bool dirty_all, dirty_column;
    box_t dirty_screen;

    // the mouse
    int mouse_key;         // the K held by the mouse, 0 for none
    int drag_knob;         // the knob dragged, 0 for none
    double drag_x, drag_y; // where the drag was, in device pixels
    double drag_rest;      // units dragged short of a step
    bool drag_out;         // OUT held by the mouse

    keymap_t keymap;
} w = {
    .start_lock = PTHREAD_MUTEX_INITIALIZER,
    .start_cond = PTHREAD_COND_INITIALIZER,
};

static void started(int result) {
    pthread_mutex_lock(&w.start_lock);
    w.start_result = result;
    w.started = true;
    pthread_cond_signal(&w.start_cond);
    pthread_mutex_unlock(&w.start_lock);
}

static void wake(void) {
    if (atomic_exchange(&w.wake_pending, true)) {
        return; // one is on its way already
    }
    SDL_Event e;
    memset(&e, 0, sizeof e);
    e.type = w.wake_event;
    if (SDL_PushEvent(&e) < 0) {
        atomic_store(&w.wake_pending, false);
    }
}

// --- the files in the home --------------------------------------------------------------------

static void home_file(char *path, size_t size, const char *name) {
    snprintf(path, size, "%s/%s", w.home[0] ? w.home : ".", name);
}

static look_t look_load(void) {
    char path[1100], text[128] = "";
    home_file(path, sizeof path, ".look");
    FILE *f = fopen(path, "r");
    if (f != NULL) {
        size_t n = fread(text, 1, sizeof text - 1, f);
        text[n] = '\0';
        fclose(f);
    }
    return look_read(text);
}

static void look_save(look_t l) {
    char path[1100], text[128];
    home_file(path, sizeof path, ".look");
    look_write(l, text, sizeof text);
    FILE *f = fopen(path, "w");
    if (f != NULL) {
        fputs(text, f);
        fclose(f);
    }
}

static bool screen_only_load(void) {
    char path[1100];
    home_file(path, sizeof path, ".screen-only");
    return access(path, F_OK) == 0;
}

static void screen_only_save(bool on) {
    char path[1100];
    home_file(path, sizeof path, ".screen-only");
    if (on) {
        FILE *f = fopen(path, "w");
        if (f != NULL) {
            fclose(f);
        }
    } else {
        unlink(path);
    }
}

// --- drawing ------------------------------------------------------------------------------------

static bool fullscreen(void) {
    return (SDL_GetWindowFlags(w.sdl) & SDL_WINDOW_FULLSCREEN) != 0;
}

static void dirty_screen_all(void) {
    w.dirty_screen = w.layout.glass;
}

// the canvas to the window's size in device pixels, and the layout for it
static bool fit(void) {
    int pw = 0, ph = 0;
    if (SDL_GetRendererOutputSize(w.renderer, &pw, &ph) != 0 || pw < 1 || ph < 1) {
        return false;
    }
    bool alone = w.screen_only || fullscreen();
    if (w.canvas != NULL && pw == w.layout.w && ph == w.layout.h && alone == w.layout.screen_only) {
        return true;
    }
    if (w.cr != NULL) {
        cairo_destroy(w.cr);
        cairo_surface_destroy(w.canvas);
        w.cr = NULL;
        w.canvas = NULL;
    }
    if (w.texture != NULL) {
        SDL_DestroyTexture(w.texture);
    }
    w.canvas = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    w.cr = cairo_create(w.canvas);
    w.texture = SDL_CreateTexture(w.renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, pw, ph);
    w.layout = layout_fit(pw, ph, alone);
    w.layout.devices = ZYXDRASIL_DEBUG;
    w.dirty_all = true;
    return w.texture != NULL && cairo_status(w.cr) == CAIRO_STATUS_SUCCESS;
}

static void upload(box_t b) {
    if (b.w <= 0 || b.h <= 0) {
        return;
    }
    cairo_surface_flush(w.canvas);
    int stride = cairo_image_surface_get_stride(w.canvas);
    const uint8_t *data = cairo_image_surface_get_data(w.canvas);
    SDL_Rect r = {b.x, b.y, b.w, b.h};
    SDL_UpdateTexture(w.texture, &r, data + b.y * stride + b.x * 4, stride);
}

static box_t clip_to(box_t b, box_t in) {
    int x0 = b.x > in.x ? b.x : in.x, y0 = b.y > in.y ? b.y : in.y;
    int x1 = b.x + b.w < in.x + in.w ? b.x + b.w : in.x + in.w;
    int y1 = b.y + b.h < in.y + in.h ? b.y + b.h : in.y + in.h;
    return (box_t){x0, y0, x1 > x0 ? x1 - x0 : 0, y1 > y0 ? y1 - y0 : 0};
}

static void render(void) {
    if (!fit()) {
        return;
    }
    const char *message = w.message_until != 0 ? w.message : NULL;
    if (w.dirty_all) {
        paint_window(w.cr, &w.layout, w.look);
        paint_column(w.cr, &w.layout, w.look, &w.panel);
        paint_screen(w.cr, &w.layout, w.look, w.shown, message);
        upload((box_t){0, 0, w.layout.w, w.layout.h});
    } else {
        if (w.dirty_column) {
            paint_column(w.cr, &w.layout, w.look, &w.panel);
            upload(w.layout.column);
        }
        box_t s = clip_to(w.dirty_screen, w.layout.glass);
        if (s.w > 0 && s.h > 0) {
            cairo_save(w.cr);
            cairo_rectangle(w.cr, s.x, s.y, s.w, s.h);
            cairo_clip(w.cr);
            paint_screen(w.cr, &w.layout, w.look, w.shown, message);
            cairo_restore(w.cr);
            upload(s);
        }
    }
    w.dirty_all = w.dirty_column = false;
    w.dirty_screen = (box_t){0, 0, 0, 0};
    SDL_RenderClear(w.renderer);
    SDL_RenderCopy(w.renderer, w.texture, NULL, NULL);
    SDL_RenderPresent(w.renderer);
}

static bool anything_dirty(void) {
    return w.dirty_all || w.dirty_column || (w.dirty_screen.w > 0 && w.dirty_screen.h > 0);
}

// a new frame: the part that changed is drawn again
static void take_frame(const uint8_t *frame) {
    int x0 = WINDOW_SCREEN_W, y0 = WINDOW_SCREEN_H, x1 = -1, y1 = -1;
    for (int y = 0; y < WINDOW_SCREEN_H; y++) {
        const uint32_t *a = (const uint32_t *)(frame + y * WINDOW_SCREEN_W * 4);
        const uint32_t *b = (const uint32_t *)(w.shown + y * WINDOW_SCREEN_W * 4);
        if (memcmp(a, b, WINDOW_SCREEN_W * 4) == 0) {
            continue;
        }
        for (int x = 0; x < WINDOW_SCREEN_W; x++) {
            if (a[x] != b[x]) {
                x0 = x < x0 ? x : x0;
                x1 = x > x1 ? x : x1;
            }
        }
        y0 = y < y0 ? y : y0;
        y1 = y;
    }
    if (x1 < 0) {
        return; // the same frame
    }
    memcpy(w.shown, frame, FRAME_BYTES);
    const layout_t *l = &w.layout;
    box_t b = {l->sx + x0 * l->pixel, l->sy + y0 * l->pixel, (x1 - x0 + 1) * l->pixel, (y1 - y0 + 1) * l->pixel};
    // with what was dirty already
    if (w.dirty_screen.w > 0 && w.dirty_screen.h > 0) {
        box_t d = w.dirty_screen;
        int right = b.x + b.w > d.x + d.w ? b.x + b.w : d.x + d.w;
        int bottom = b.y + b.h > d.y + d.h ? b.y + b.h : d.y + d.h;
        b.x = b.x < d.x ? b.x : d.x;
        b.y = b.y < d.y ? b.y : d.y;
        b.w = right - b.x;
        b.h = bottom - b.y;
    }
    w.dirty_screen = b;
}

// --- the look and messages ---------------------------------------------------------------------

static void show_message(const char *text, int ms) {
    snprintf(w.message, sizeof w.message, "%s", text);
    Uint32 until = SDL_GetTicks() + (Uint32)(ms > 0 ? ms : MESSAGE_MS);
    w.message_until = until != 0 ? until : 1;
    dirty_screen_all();
}

static void use_look(look_t l, bool say) {
    l = look_valid(l);
    int was = look_pack(w.look);
    w.look = l;
    atomic_store(&look_now, look_pack(l));
    if (look_pack(l) == was) {
        return;
    }
    look_save(l);
    w.dirty_all = true;
    grid_window_look(l);
    arc_window_look(l);
    if (say) {
        char text[48];
        snprintf(text, sizeof text, "color: %s", look_color_name(l.color));
        show_message(text, 2000);
    }
}

// --- norns' controls, shown moving in the column ------------------------------------------------

static void on_key(int n, int z) {
    if (n >= 1 && n <= 3) {
        w.panel.key_down[n - 1] = z != 0;
        w.dirty_column = true;
    }
    if (w.owner.key != NULL) {
        w.owner.key(n, z);
    }
}

static void on_enc(int n, int delta) {
    if (n >= 1 && n <= 3) {
        w.panel.knob_turns[n - 1] += delta;
        w.dirty_column = true;
    }
    if (w.owner.enc != NULL) {
        w.owner.enc(n, delta);
    }
}

static void on_keyboard(int code, int value) {
    if (w.owner.keyboard != NULL) {
        w.owner.keyboard(code, value);
    }
}

// --- the mouse ----------------------------------------------------------------------------------

// a point in the window (points) in device pixels
static void to_pixels(int x, int y, double *px, double *py) {
    int ww = 1, wh = 1;
    SDL_GetWindowSize(w.sdl, &ww, &wh);
    *px = x * (double)w.layout.w / (ww > 0 ? ww : 1);
    *py = y * (double)w.layout.h / (wh > 0 ? wh : 1);
}

static void set_hover(control_t c) {
    if (c == w.panel.hover) {
        return;
    }
    w.panel.hover = c;
    SDL_SetCursor(c != CONTROL_NONE ? w.hand : w.arrow);
    w.dirty_column = true;
}

// let go of whatever the mouse holds
static void mouse_let_go(void) {
    if (w.mouse_key != 0) {
        on_key(w.mouse_key, 0);
        w.mouse_key = 0;
    }
    w.drag_knob = 0;
    w.drag_out = false;
    if (w.panel.pressed != CONTROL_NONE) {
        w.panel.pressed = CONTROL_NONE;
        w.dirty_column = true;
    }
}

// an audio control for the owner
static void tell(const char *what, double value) {
    if (w.owner.control != NULL) {
        w.owner.control(what, value);
    }
}

// OUT to where the mouse is along it: shown at once, and told
static void out_to(double x) {
    double v = layout_out_value(&w.layout, x);
    if (v != w.panel.out_level || w.panel.muted) {
        w.panel.out_level = v;
        w.panel.muted = false;
        w.dirty_column = true;
        tell("out", v);
    }
}

// the GRID toggle shows whether the grid's window is open (it closes from its own window too)
static void grid_shown(void) {
    bool open = grid_window_is_open();
    atomic_store(&grid_open_now, open);
    if (open != w.panel.grid_open) {
        w.panel.grid_open = open;
        w.dirty_column = true;
    }
}

static void grid_open_close(void) {
    if (!grid_window_toggle(w.look)) {
        show_message("GRID: can't open", 0);
    }
    grid_shown();
}

static void arc_shown(void) {
    bool open = arc_window_is_open();
    atomic_store(&arc_open_now, open);
    if (open != w.panel.arc_open) {
        w.panel.arc_open = open;
        w.dirty_column = true;
    }
}

static void arc_open_close(void) {
    if (!arc_window_toggle(w.look)) {
        show_message("ARC: can't open", 0);
    }
    arc_shown();
}

// a click on a control that isn't a key or a knob
static void clicked(control_t c) {
    switch (c) {
    case CONTROL_COLOR:
        use_look(look_next(w.look), true);
        break;
    case CONTROL_INPUT:
        tell("input", 0);
        break;
    case CONTROL_PLUGIN:
        tell("plugin", 0);
        break;
    case CONTROL_MUTE:
        tell("mute", 0);
        break;
    case CONTROL_METER:
        tell("meter", 0);
        break;
    case CONTROL_GRID:
        grid_open_close();
        break;
    case CONTROL_ARC:
        arc_open_close();
        break;
    default:
        break;
    }
}

// the left button went down (or up) at wx, wy in the window; clicks: 2 for a double click
static void left_button(int wx, int wy, bool down, int clicks) {
    double x, y;
    to_pixels(wx, wy, &x, &y);
    control_t c = layout_hit(&w.layout, x, y);
    if (down) {
        if (w.mouse_key != 0 || w.drag_knob != 0 || w.panel.pressed != CONTROL_NONE) {
            return; // already holding something
        }
        if (c >= CONTROL_K1 && c <= CONTROL_K3) {
            w.mouse_key = c - CONTROL_K1 + 1;
            on_key(w.mouse_key, 1);
        } else if (c >= CONTROL_E1 && c <= CONTROL_E3) {
            w.drag_knob = c - CONTROL_E1 + 1;
            w.drag_x = x;
            w.drag_y = y;
            w.drag_rest = 0;
            w.panel.pressed = c;
            w.dirty_column = true;
        } else if (c == CONTROL_OUT) {
            w.panel.pressed = c;
            w.drag_out = true;
            w.dirty_column = true;
            if (clicks >= 2) {
                tell("out_reset", 0);
            } else {
                out_to(x);
            }
        } else if (c != CONTROL_NONE) {
            w.panel.pressed = c;
            w.dirty_column = true;
        }
        return;
    }
    control_t pressed = w.panel.pressed;
    bool was_dragged = w.drag_knob != 0 || w.drag_out;
    mouse_let_go();
    if (!was_dragged && pressed != CONTROL_NONE && pressed == c) {
        clicked(c);
    }
    set_hover(c);
}

// a modifier key is held (KMOD_*)
static bool holding(int modifiers) {
    return (SDL_GetModState() & modifiers) != 0;
}

static void mouse_motion(const SDL_MouseMotionEvent *m) {
    double x, y;
    to_pixels(m->x, m->y, &x, &y);
    if (w.drag_knob != 0) {
        // up and right turn it up
        double step = DRAG_UNITS * (holding(KMOD_SHIFT) ? 4 : 1) / (holding(KMOD_CTRL) ? 4 : 1);
        w.drag_rest += ((x - w.drag_x) - (y - w.drag_y)) / w.layout.unit;
        w.drag_x = x;
        w.drag_y = y;
        int steps = (int)(w.drag_rest / step);
        if (steps != 0) {
            w.drag_rest -= steps * step;
            on_enc(w.drag_knob, steps);
        }
        return;
    }
    if (w.drag_out) {
        out_to(x);
        return;
    }
    if (w.mouse_key != 0 || w.panel.pressed != CONTROL_NONE) {
        return;
    }
    set_hover(layout_hit(&w.layout, x, y));
}

static void mouse_wheel(const SDL_MouseWheelEvent *e) {
    int delta = e->direction == SDL_MOUSEWHEEL_FLIPPED ? -e->y : e->y;
    if (delta == 0) {
        return;
    }
    double x, y;
    to_pixels(e->mouseX, e->mouseY, &x, &y);
    control_t c = layout_hit(&w.layout, x, y);
    if (c == CONTROL_OUT || c == CONTROL_MUTE) {
        tell("out_step", delta);
        return;
    }
    on_enc(c >= CONTROL_E1 && c <= CONTROL_E3 ? c - CONTROL_E1 + 1 : layout_wheel_encoder(&w.layout, x, y), delta);
}

// --- the keyboard ----------------------------------------------------------------------------

static void set_title(void) {
    char title[128];
    snprintf(title, sizeof title, keymap_norns_mode(&w.keymap) ? "%s · keys" : "%s", w.title);
    SDL_SetWindowTitle(w.sdl, title);
}

static void toggle_screen_only(void) {
    w.screen_only = !w.screen_only;
    screen_only_save(w.screen_only);
    if (!fullscreen()) {
        int ww, wh;
        SDL_GetWindowSize(w.sdl, &ww, &wh);
        if (w.screen_only) {
            // the screen's shape, as wide as the window was
            w.window_w = ww;
            w.window_h = wh;
            SDL_SetWindowSize(w.sdl, ww, ww / 2);
        } else {
            SDL_SetWindowSize(w.sdl, w.window_w > 0 ? w.window_w : START_W, w.window_h > 0 ? w.window_h : START_H);
        }
    }
    w.dirty_all = true;
}

static void keyboard(const SDL_KeyboardEvent *k) {
    SDL_Scancode sc = k->keysym.scancode;
    // the window's own keys, never norns'
    if ((ZYXDRASIL_DEBUG && (sc == SDL_SCANCODE_F6 || sc == SDL_SCANCODE_F7)) || sc == SDL_SCANCODE_F10 || sc == SDL_SCANCODE_F11 || sc == SDL_SCANCODE_F12) {
        if (k->type != SDL_KEYDOWN || k->repeat) {
            return;
        }
        if (sc == SDL_SCANCODE_F6) {
            grid_open_close();
        } else if (sc == SDL_SCANCODE_F7) {
            arc_open_close();
        } else if (sc == SDL_SCANCODE_F10) {
            toggle_screen_only();
        } else if (sc == SDL_SCANCODE_F11) {
            SDL_SetWindowFullscreen(w.sdl, fullscreen() ? 0 : SDL_WINDOW_FULLSCREEN_DESKTOP);
            w.dirty_all = true;
        } else {
            use_look(look_next(w.look), true);
        }
        return;
    }
    if (!atomic_load(&w.keys_on)) {
        return;
    }
    keymods_t mods = {.alt = holding(KMOD_LALT), .shift = holding(KMOD_SHIFT)};
    if (keymap_key(&w.keymap, sc, k->type == SDL_KEYDOWN, k->repeat != 0, mods, &w.mine)) {
        set_title();
        show_message(keymap_norns_mode(&w.keymap) ? "keys: norns (Alt + Esc: off)" : "keys: typing", 2000);
    }
}

// --- the thread ---------------------------------------------------------------------------------

static void read_inbox(void) {
    atomic_store(&w.wake_pending, false);
    static uint8_t frame[FRAME_BYTES];
    char message[sizeof inbox.message];
    pthread_mutex_lock(&inbox.lock);
    bool fresh = inbox.frame_new, look_new = inbox.look_new, message_new = inbox.message_new;
    if (fresh) {
        memcpy(frame, inbox.frame, FRAME_BYTES);
    }
    look_t look = inbox.look;
    memcpy(message, inbox.message, sizeof message);
    int ms = inbox.message_ms;
    bool audio_new = inbox.audio_new;
    window_audio_t audio = inbox.audio;
    bool meter_new = inbox.meter_new;
    window_meter_t meter = inbox.meter;
    int grid_want = inbox.grid_want, arc_want = inbox.arc_want;
    inbox.frame_new = inbox.look_new = inbox.message_new = inbox.audio_new = inbox.meter_new = false;
    inbox.grid_want = inbox.arc_want = -1;
    pthread_mutex_unlock(&inbox.lock);
    if (grid_want >= 0 && (grid_want == 1) != grid_window_is_open()) {
        grid_open_close();
    }
    if (arc_want >= 0 && (arc_want == 1) != arc_window_is_open()) {
        arc_open_close();
    }
    if (audio_new) {
        w.panel.input = audio.input;
        w.panel.plugin_open = audio.plugin;
        w.panel.muted = audio.muted;
        // while the mouse moves OUT, the window's own value stands
        if (!w.drag_out) {
            w.panel.out_level = audio.out_level;
        }
        w.dirty_column = true;
    }
    if (meter_new) {
        w.panel.dsp = meter.dsp;
        w.panel.drops = meter.drops;
        w.panel.dsp_high = meter.dsp_high;
        w.panel.drop_fresh = meter.drop_fresh;
        w.dirty_column = true;
    }
    if (look_new) {
        use_look(look, false);
    }
    if (fresh) {
        take_frame(frame);
    }
    if (message_new) {
        show_message(message, ms);
    }
    grid_window_lights();
    arc_window_lights();
}

static void handle(const SDL_Event *e) {
    if (e->type == w.wake_event) {
        read_inbox();
        return;
    }
    // the grid's window has its own
    if (grid_window_handle(e)) {
        grid_shown();
        return;
    }
    if (arc_window_handle(e)) {
        arc_shown();
        return;
    }
    switch (e->type) {
    case SDL_KEYDOWN:
    case SDL_KEYUP:
        keyboard(&e->key);
        break;
    case SDL_MOUSEBUTTONDOWN:
    case SDL_MOUSEBUTTONUP:
        if (e->button.button == SDL_BUTTON_LEFT) {
            left_button(e->button.x, e->button.y, e->type == SDL_MOUSEBUTTONDOWN, e->button.clicks);
        }
        break;
    case SDL_MOUSEMOTION:
        mouse_motion(&e->motion);
        break;
    case SDL_MOUSEWHEEL:
        mouse_wheel(&e->wheel);
        break;
    case SDL_WINDOWEVENT:
        switch (e->window.event) {
        case SDL_WINDOWEVENT_FOCUS_LOST:
            // nothing stays held when the window loses the keyboard
            keymap_release_all(&w.keymap, &w.mine);
            mouse_let_go();
            break;
        case SDL_WINDOWEVENT_LEAVE:
            if (w.drag_knob == 0 && w.mouse_key == 0) {
                set_hover(CONTROL_NONE);
            }
            break;
        case SDL_WINDOWEVENT_SIZE_CHANGED:
        case SDL_WINDOWEVENT_EXPOSED:
            w.dirty_all = true;
            break;
        case SDL_WINDOWEVENT_CLOSE:
            // the close button: norns quits the way SLEEP does, and closes this window
            if (w.owner.close != NULL) {
                w.owner.close();
            }
            break;
        default:
            break;
        }
        break;
    case SDL_QUIT:
        // not the close button (a window's close no longer quits SDL, window_main): a
        // signal SDL caught. norns quits the same way
        if (w.owner.close != NULL) {
            w.owner.close();
        }
        break;
    default:
        break;
    }
}

static bool open_window(void) {
    w.screen_only = screen_only_load();
    w.sdl = SDL_CreateWindow(w.title, SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, START_W,
                             w.screen_only ? START_W / 2 : START_H, SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI);
    if (w.sdl == NULL) {
        return false;
    }
    SDL_SetWindowMinimumSize(w.sdl, 256, 128);
    w.renderer = SDL_CreateRenderer(w.sdl, -1, SDL_RENDERER_PRESENTVSYNC);
    if (w.renderer == NULL) {
        // no GPU renderer: SDL's own
        w.renderer = SDL_CreateRenderer(w.sdl, -1, SDL_RENDERER_SOFTWARE);
    }
    if (w.renderer == NULL) {
        return false;
    }
    w.hand = SDL_CreateSystemCursor(SDL_SYSTEM_CURSOR_HAND);
    w.arrow = SDL_CreateSystemCursor(SDL_SYSTEM_CURSOR_ARROW);
    w.look = look_load();
    atomic_store(&look_now, look_pack(w.look));
    w.panel = (panel_t){.input = INPUT_OFF, .out_level = 1.0, .dsp = -1};
    memset(w.shown, 0, sizeof w.shown); // black until norns' first frame
    keymap_init(&w.keymap);
    return fit();
}

static void close_window(void) {
    if (w.cr != NULL) {
        cairo_destroy(w.cr);
        cairo_surface_destroy(w.canvas);
    }
    if (w.texture != NULL) {
        SDL_DestroyTexture(w.texture);
    }
    if (w.hand != NULL) {
        SDL_FreeCursor(w.hand);
    }
    if (w.arrow != NULL) {
        SDL_FreeCursor(w.arrow);
    }
    if (w.renderer != NULL) {
        SDL_DestroyRenderer(w.renderer);
    }
    if (w.sdl != NULL) {
        SDL_DestroyWindow(w.sdl);
    }
    w.cr = NULL;
    w.canvas = NULL;
    w.texture = NULL;
    w.hand = w.arrow = NULL;
    w.renderer = NULL;
    w.sdl = NULL;
}

static void *window_main(void *arg) {
    (void)arg;
    // the window's name in the desktop's task list, as the .desktop file has it
    SDL_SetHint(SDL_HINT_APP_NAME, "Zyxdrasil");
    // SDL turns the screensaver off by default: it keeps working here
    SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "1");
    // the canvas is the window's own size: no smoothing when it is copied
    SDL_SetHint(SDL_HINT_RENDER_SCALE_QUALITY, "nearest");
    // with the grid's window open, closing either is its own event (SDL_WINDOWEVENT_CLOSE),
    // never "quit"
    SDL_SetHint(SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0");

    if (SDL_InitSubSystem(SDL_INIT_VIDEO) != 0) {
        fprintf(stderr, "window: no display (%s)\n", SDL_GetError());
        started(-1);
        return NULL;
    }
    w.wake_event = SDL_RegisterEvents(1);
    grid_owner_t devices = {.plug = w.owner.device_plug, .unplug = w.owner.device_unplug, .wake = wake};
    grid_window_init(w.home, devices);
    arc_window_init(devices);
    if (!open_window()) {
        fprintf(stderr, "window: can't open (%s)\n", SDL_GetError());
        close_window();
        SDL_QuitSubSystem(SDL_INIT_VIDEO);
        started(-1);
        return NULL;
    }
    render();
    started(0);

    SDL_Event e;
    while (!atomic_load(&w.stop)) {
        // asleep until something happens, or a message is due to go
        int got;
        if (w.message_until != 0) {
            Sint32 left = (Sint32)(w.message_until - SDL_GetTicks());
            got = SDL_WaitEventTimeout(&e, left > 0 ? left : 0);
        } else {
            got = SDL_WaitEvent(&e);
        }
        if (got) {
            do {
                handle(&e);
            } while (!atomic_load(&w.stop) && SDL_PollEvent(&e));
        }
        if (w.message_until != 0 && (Sint32)(w.message_until - SDL_GetTicks()) <= 0) {
            w.message_until = 0;
            dirty_screen_all();
        }
        if (anything_dirty() && !atomic_load(&w.stop)) {
            render();
        }
        if (!atomic_load(&w.stop)) {
            grid_window_render();
            arc_window_render();
        }
    }

    grid_window_stop();
    arc_window_stop();
    close_window();
    SDL_QuitSubSystem(SDL_INIT_VIDEO);
    return NULL;
}

// --- from other threads ---------------------------------------------------------------------

int window_start(const char *title, const char *home, const window_events_t *events) {
    if (atomic_load(&w.running)) {
        return 0;
    }
    snprintf(w.title, sizeof w.title, "%s", title);
    snprintf(w.home, sizeof w.home, "%s", home != NULL ? home : "");
    w.owner = *events;
    w.mine = (window_events_t){
        .key = on_key, .enc = on_enc, .keyboard = on_keyboard, .close = events->close, .control = events->control};
    w.started = false;
    atomic_store(&w.stop, false);
    atomic_store(&w.wake_pending, false);

    if (pthread_create(&w.thread, NULL, window_main, NULL) != 0) {
        fprintf(stderr, "window: no thread\n");
        return -1;
    }
    pthread_setname_np(w.thread, "window");

    pthread_mutex_lock(&w.start_lock);
    while (!w.started) {
        pthread_cond_wait(&w.start_cond, &w.start_lock);
    }
    int result = w.start_result;
    pthread_mutex_unlock(&w.start_lock);

    if (result != 0) {
        pthread_join(w.thread, NULL);
        return -1;
    }
    atomic_store(&w.running, true);
    return 0;
}

void window_stop(void) {
    if (!atomic_exchange(&w.running, false)) {
        return;
    }
    atomic_store(&w.keys_on, false);
    atomic_store(&w.stop, true);
    atomic_store(&w.wake_pending, false);
    wake();
    pthread_join(w.thread, NULL);
}

void window_frame(const uint8_t *pixels, int stride) {
    if (!atomic_load(&w.running)) {
        return;
    }
    pthread_mutex_lock(&inbox.lock);
    for (int y = 0; y < WINDOW_SCREEN_H; y++) {
        memcpy(inbox.frame + y * WINDOW_SCREEN_W * 4, pixels + y * stride, WINDOW_SCREEN_W * 4);
    }
    inbox.frame_new = true;
    pthread_mutex_unlock(&inbox.lock);
    wake();
}

void window_keys_enable(bool on) {
    atomic_store(&w.keys_on, on);
}

look_t window_look(void) {
    return look_unpack(atomic_load(&look_now));
}

void window_set_look(look_t look) {
    if (!atomic_load(&w.running)) {
        return;
    }
    look = look_valid(look);
    pthread_mutex_lock(&inbox.lock);
    inbox.look = look;
    inbox.look_new = true;
    pthread_mutex_unlock(&inbox.lock);
    atomic_store(&look_now, look_pack(look));
    wake();
}

void window_message(const char *text, int ms) {
    if (!atomic_load(&w.running) || text == NULL) {
        return;
    }
    pthread_mutex_lock(&inbox.lock);
    snprintf(inbox.message, sizeof inbox.message, "%s", text);
    inbox.message_ms = ms;
    inbox.message_new = true;
    pthread_mutex_unlock(&inbox.lock);
    wake();
}

void window_set_meter(window_meter_t meter) {
    if (!atomic_load(&w.running)) {
        return;
    }
    pthread_mutex_lock(&inbox.lock);
    inbox.meter = meter;
    inbox.meter_new = true;
    pthread_mutex_unlock(&inbox.lock);
    wake();
}

void window_set_audio(window_audio_t audio) {
    if (!atomic_load(&w.running)) {
        return;
    }
    pthread_mutex_lock(&inbox.lock);
    inbox.audio = audio;
    inbox.audio_new = true;
    pthread_mutex_unlock(&inbox.lock);
    wake();
}

bool window_grid(int open) {
    if (!ZYXDRASIL_DEBUG || !atomic_load(&w.running)) {
        return false;
    }
    if (open == 0 || open == 1) {
        pthread_mutex_lock(&inbox.lock);
        inbox.grid_want = open;
        pthread_mutex_unlock(&inbox.lock);
        wake();
    }
    return atomic_load(&grid_open_now);
}

bool window_arc(int open) {
    if (!ZYXDRASIL_DEBUG || !atomic_load(&w.running)) {
        return false;
    }
    if (open == 0 || open == 1) {
        pthread_mutex_lock(&inbox.lock);
        inbox.arc_want = open;
        pthread_mutex_unlock(&inbox.lock);
        wake();
    }
    return atomic_load(&arc_open_now);
}
