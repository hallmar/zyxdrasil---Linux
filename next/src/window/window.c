// Zyxdrasil's window: see window.h.

#include "window.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

#include <SDL2/SDL.h>

#include "keymap.h"

#define FRAME_BYTES (WINDOW_SCREEN_W * WINDOW_SCREEN_H * 4)

static struct {
    pthread_t thread;
    atomic_bool running; // read by norns' threads (window_frame)

    // set by window_start, read by the thread
    char title[128];
    int scale;
    window_events_t events;

    // the thread's start: 0 open, -1 failed; `started` once it is known
    pthread_mutex_t start_lock;
    pthread_cond_t start_cond;
    bool started;
    int start_result;

    // the newest frame, handed over from norns' thread
    pthread_mutex_t frame_lock;
    uint8_t frame[FRAME_BYTES];
    bool frame_new;

    // SDL's event for "look at the frame" / "stop", and whether one is on its way
    Uint32 wake_event;
    atomic_bool wake_pending;
    atomic_bool stop;
    atomic_bool keys_on;

    keymap_t keymap;
} w = {
    .start_lock = PTHREAD_MUTEX_INITIALIZER,
    .start_cond = PTHREAD_COND_INITIALIZER,
    .frame_lock = PTHREAD_MUTEX_INITIALIZER,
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

// the screen in the middle of the window, each pixel as a whole number of the display's
// pixels: sharp at any size
static SDL_Rect screen_rect(SDL_Renderer *r) {
    int ww, wh;
    if (SDL_GetRendererOutputSize(r, &ww, &wh) != 0) {
        ww = WINDOW_SCREEN_W;
        wh = WINDOW_SCREEN_H;
    }
    int s = ww / WINDOW_SCREEN_W < wh / WINDOW_SCREEN_H ? ww / WINDOW_SCREEN_W : wh / WINDOW_SCREEN_H;
    if (s < 1) {
        s = 1;
    }
    SDL_Rect d = {(ww - WINDOW_SCREEN_W * s) / 2, (wh - WINDOW_SCREEN_H * s) / 2, WINDOW_SCREEN_W * s,
                  WINDOW_SCREEN_H * s};
    return d;
}

static void draw(SDL_Renderer *r, SDL_Texture *t) {
    SDL_SetRenderDrawColor(r, 0, 0, 0, 255);
    SDL_RenderClear(r);
    SDL_Rect d = screen_rect(r);
    SDL_RenderCopy(r, t, NULL, &d);
    SDL_RenderPresent(r);
}

static void on_key(const SDL_KeyboardEvent *k) {
    if (!atomic_load(&w.keys_on)) {
        return;
    }
    bool alt = (SDL_GetModState() & KMOD_LALT) != 0;
    keymap_key(&w.keymap, k->keysym.scancode, k->type == SDL_KEYDOWN, k->repeat != 0, alt, &w.events);
}

static void *window_main(void *arg) {
    (void)arg;

    // the window's name in the desktop's task list, as the .desktop file has it
    SDL_SetHint(SDL_HINT_APP_NAME, "Zyxdrasil");
    // the screen's pixels stay square and sharp
    SDL_SetHint(SDL_HINT_RENDER_SCALE_QUALITY, "nearest");
    // SDL turns the screensaver off by default: it keeps working here
    SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "1");

    if (SDL_InitSubSystem(SDL_INIT_VIDEO) != 0) {
        fprintf(stderr, "window: no display (%s)\n", SDL_GetError());
        started(-1);
        return NULL;
    }
    w.wake_event = SDL_RegisterEvents(1);

    SDL_Window *win = SDL_CreateWindow(w.title, SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                                       WINDOW_SCREEN_W * w.scale, WINDOW_SCREEN_H * w.scale,
                                       SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI);
    SDL_Renderer *r = win ? SDL_CreateRenderer(win, -1, SDL_RENDERER_PRESENTVSYNC) : NULL;
    if (win && !r) {
        // no GPU renderer: SDL's own
        r = SDL_CreateRenderer(win, -1, SDL_RENDERER_SOFTWARE);
    }
    SDL_Texture *t = r ? SDL_CreateTexture(r, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING,
                                           WINDOW_SCREEN_W, WINDOW_SCREEN_H)
                       : NULL;
    if (!t) {
        fprintf(stderr, "window: can't open (%s)\n", SDL_GetError());
        if (r) SDL_DestroyRenderer(r);
        if (win) SDL_DestroyWindow(win);
        SDL_QuitSubSystem(SDL_INIT_VIDEO);
        started(-1);
        return NULL;
    }
    SDL_SetWindowMinimumSize(win, WINDOW_SCREEN_W, WINDOW_SCREEN_H);
    keymap_init(&w.keymap);

    // black until norns' first frame
    static uint8_t shown[FRAME_BYTES];
    memset(shown, 0, sizeof shown);
    SDL_UpdateTexture(t, NULL, shown, WINDOW_SCREEN_W * 4);
    draw(r, t);
    started(0);

    SDL_Event e;
    while (!atomic_load(&w.stop)) {
        if (!SDL_WaitEvent(&e)) {
            continue;
        }
        bool redraw = false;
        do {
            if (e.type == w.wake_event) {
                atomic_store(&w.wake_pending, false);
                pthread_mutex_lock(&w.frame_lock);
                bool fresh = w.frame_new;
                if (fresh) {
                    memcpy(shown, w.frame, FRAME_BYTES);
                    w.frame_new = false;
                }
                pthread_mutex_unlock(&w.frame_lock);
                if (fresh) {
                    SDL_UpdateTexture(t, NULL, shown, WINDOW_SCREEN_W * 4);
                    redraw = true;
                }
            } else if (e.type == SDL_KEYDOWN || e.type == SDL_KEYUP) {
                on_key(&e.key);
            } else if (e.type == SDL_WINDOWEVENT) {
                if (e.window.event == SDL_WINDOWEVENT_FOCUS_LOST) {
                    keymap_release_all(&w.keymap, &w.events);
                } else if (e.window.event == SDL_WINDOWEVENT_SIZE_CHANGED ||
                           e.window.event == SDL_WINDOWEVENT_EXPOSED) {
                    redraw = true;
                }
            } else if (e.type == SDL_QUIT) {
                // the close button: norns quits the way SLEEP does, and closes this window
                if (w.events.close) {
                    w.events.close();
                }
            }
        } while (!atomic_load(&w.stop) && SDL_PollEvent(&e));
        if (redraw) {
            draw(r, t);
        }
    }

    SDL_DestroyTexture(t);
    SDL_DestroyRenderer(r);
    SDL_DestroyWindow(win);
    SDL_QuitSubSystem(SDL_INIT_VIDEO);
    return NULL;
}

int window_start(const char *title, int scale, const window_events_t *events) {
    if (w.running) {
        return 0;
    }
    snprintf(w.title, sizeof w.title, "%s", title);
    w.scale = scale < 1 ? 1 : scale > 16 ? 16 : scale;
    w.events = *events;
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
    w.running = true;
    return 0;
}

void window_stop(void) {
    if (!w.running) {
        return;
    }
    w.running = false;
    atomic_store(&w.keys_on, false);
    atomic_store(&w.stop, true);
    atomic_store(&w.wake_pending, false);
    wake();
    pthread_join(w.thread, NULL);
}

void window_frame(const uint8_t *pixels, int stride) {
    if (!w.running) {
        return;
    }
    pthread_mutex_lock(&w.frame_lock);
    for (int y = 0; y < WINDOW_SCREEN_H; y++) {
        memcpy(w.frame + y * WINDOW_SCREEN_W * 4, pixels + y * stride, WINDOW_SCREEN_W * 4);
    }
    w.frame_new = true;
    pthread_mutex_unlock(&w.frame_lock);
    wake();
}

void window_keys_enable(bool on) {
    atomic_store(&w.keys_on, on);
}
