/*
 * plugin_rack.c: a CLAP plugin played by Zyxdrasil, as a synth plugged into a norns' input.
 *
 * linux/zyxdrasil.sh starts it next to norns and stops it with norns; it runs with the
 * user's own HOME (plugins keep their ROMs and settings there) and NORNS_HOME set to the
 * Zyxdrasil home. it is its own process, so a plugin that crashes takes only this down.
 *
 * - jack client "zyxdrasil-rack": out_1, out_2, the plugin's main output. the PLUG input
 *   (src/audio/input_router.c) links them to crone:input_1/2, the norns input.
 * - ALSA sequencer client "Zyxdrasil rack": its port takes norns' "Zyxdrasil MIDI" port
 *   (norns' device_midi.cc, patches/norns/05-midi-port-name.patch), what Zyxdrasil sends to its "virtual" MIDI device,
 *   and is linked again whenever norns comes back.
 * - the plugin's own window (CLAP gui, embedded in an X11 window of ours), its timers and
 *   file descriptors (JUCE plugins need both), all on this main thread.
 * - matron says what to do over <home>/.plugin-rack.sock (src/rack/rack_proto.h).
 * - <home>/rack/current: the plugin in use, loaded again at the next start;
 *   <home>/rack/state/<id>: each plugin's state, saved when it changes and on exit, so a
 *   plugin chosen again comes back as it was; <home>/rack/plugins.tsv: the plugins found.
 *
 * plugin_rack --scan <file>: the plugins found, one per line, into file (the rack runs this
 * as a process of its own: a plugin that crashes while it is looked at spoils only the scan)
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <alsa/asoundlib.h>
#include <errno.h>
#include <fcntl.h>
#include <jack/jack.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <X11/Xlib.h>
#include <X11/Xutil.h>

#include "rack_host.h"
#include "rack_proto.h"

#define RACK "plugin_rack"
#define MAX_FRAMES 4096 // the largest block the plugin is ever given
#define MIN_FRAMES 32
#define RING 1024
#define SAVE_DELAY 2.0 // seconds after the plugin says its state changed

static char home[2048], rack_dir[2200], self_path[4096];
static volatile sig_atomic_t quit = 0;
static int wake_pipe[2] = {-1, -1};

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static void wake(void *ctx) {
    (void)ctx;
    char c = 1;
    if (write(wake_pipe[1], &c, 1) < 0) {
        // full: the main thread wakes anyway
    }
}

static void on_signal(int sig) {
    (void)sig;
    quit = 1;
    wake(NULL);
}

//--- MIDI: ALSA thread -> ring -> audio thread

static rack_midi_t ring[RING];
static atomic_uint ring_w, ring_r;

static void ring_push(const uint8_t *data, int n) {
    unsigned w = atomic_load_explicit(&ring_w, memory_order_relaxed);
    unsigned r = atomic_load_explicit(&ring_r, memory_order_acquire);
    if (w - r >= RING) {
        return; // full: dropped
    }
    rack_midi_t *m = &ring[w % RING];
    memcpy(m->data, data, (size_t)n);
    m->size = (uint8_t)n;
    atomic_store_explicit(&ring_w, w + 1, memory_order_release);
}

static int ring_pop(rack_midi_t *out, int max) {
    unsigned r = atomic_load_explicit(&ring_r, memory_order_relaxed);
    unsigned w = atomic_load_explicit(&ring_w, memory_order_acquire);
    int n = 0;
    while (r != w && n < max) {
        out[n++] = ring[r % RING];
        r++;
    }
    atomic_store_explicit(&ring_r, r, memory_order_release);
    return n;
}

// norns' virtual MIDI device: client "Zyxdrasil", port "Zyxdrasil MIDI"
static bool find_norns_port(snd_seq_t *seq, int *client, int *port) {
    snd_seq_client_info_t *ci;
    snd_seq_port_info_t *pi;
    snd_seq_client_info_alloca(&ci);
    snd_seq_port_info_alloca(&pi);
    snd_seq_client_info_set_client(ci, -1);
    while (snd_seq_query_next_client(seq, ci) >= 0) {
        if (strcmp(snd_seq_client_info_get_name(ci), "Zyxdrasil") != 0) {
            continue;
        }
        int c = snd_seq_client_info_get_client(ci);
        snd_seq_port_info_set_client(pi, c);
        snd_seq_port_info_set_port(pi, -1);
        while (snd_seq_query_next_port(seq, pi) >= 0) {
            if (strcmp(snd_seq_port_info_get_name(pi), "Zyxdrasil MIDI") == 0) {
                *client = c;
                *port = snd_seq_port_info_get_port(pi);
                return true;
            }
        }
    }
    return false;
}

static void keep_linked(snd_seq_t *seq, int my_port) {
    int c, p;
    if (!find_norns_port(seq, &c, &p)) {
        return;
    }
    snd_seq_port_subscribe_t *sub;
    snd_seq_port_subscribe_alloca(&sub);
    snd_seq_addr_t sender = {(unsigned char)c, (unsigned char)p};
    snd_seq_addr_t dest = {(unsigned char)snd_seq_client_id(seq), (unsigned char)my_port};
    snd_seq_port_subscribe_set_sender(sub, &sender);
    snd_seq_port_subscribe_set_dest(sub, &dest);
    if (snd_seq_get_port_subscription(seq, sub) == 0) {
        return;
    }
    if (snd_seq_connect_from(seq, my_port, c, p) == 0) {
        fprintf(stderr, RACK ": MIDI from Zyxdrasil (sequencer %d:%d)\n", c, p);
    }
}

static void *midi_thread(void *arg) {
    (void)arg;
    snd_seq_t *seq;
    if (snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, SND_SEQ_NONBLOCK) < 0) {
        fprintf(stderr, RACK ": no ALSA sequencer: no MIDI for the plugin\n");
        return NULL;
    }
    snd_seq_set_client_name(seq, "Zyxdrasil rack");
    int port = snd_seq_create_simple_port(seq, "in", SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE,
                                          SND_SEQ_PORT_TYPE_MIDI_GENERIC | SND_SEQ_PORT_TYPE_APPLICATION);
    snd_midi_event_t *dec;
    snd_midi_event_new(64, &dec);
    snd_midi_event_no_status(dec, 1);
    int nfd = snd_seq_poll_descriptors_count(seq, POLLIN);
    struct pollfd fds[8];
    if (nfd > 8) {
        nfd = 8;
    }
    snd_seq_poll_descriptors(seq, fds, (unsigned)nfd, POLLIN);
    double next_link = 0;
    while (!quit) {
        if (now_s() >= next_link) {
            keep_linked(seq, port);
            next_link = now_s() + 1.0;
        }
        poll(fds, (nfds_t)nfd, 250);
        snd_seq_event_t *ev;
        while (snd_seq_event_input(seq, &ev) >= 0 && ev != NULL) {
            uint8_t buf[64];
            long n = snd_midi_event_decode(dec, buf, sizeof buf, ev);
            if (n >= 1 && n <= 3 && (buf[0] & 0x80) && buf[0] < 0xf0) {
                ring_push(buf, (int)n);
            }
        }
    }
    snd_midi_event_free(dec);
    snd_seq_close(seq);
    return NULL;
}

//--- audio

static jack_client_t *jack;
static jack_port_t *out_port[2];
static _Atomic(rack_host_t *) audio_plug;
static _Atomic(rack_host_t *) audio_seen;

static int process(jack_nframes_t n, void *arg) {
    (void)arg;
    static rack_host_t *cur = NULL;
    rack_on_audio_thread = true;
    float *l = jack_port_get_buffer(out_port[0], n);
    float *r = jack_port_get_buffer(out_port[1], n);
    rack_host_t *p = atomic_load(&audio_plug);
    if (p != cur) {
        if (cur != NULL) {
            rack_host_stop_processing(cur);
        }
        cur = p;
        atomic_store(&audio_seen, cur);
    }
    rack_midi_t m[256];
    int nm = ring_pop(m, 256);
    if (cur != NULL) {
        rack_host_process(cur, n, m, nm, l, r);
    } else {
        memset(l, 0, n * sizeof(float));
        memset(r, 0, n * sizeof(float));
    }
    return 0;
}

static void on_jack_shutdown(void *arg) {
    (void)arg;
    fprintf(stderr, RACK ": jack went away\n");
    quit = 1;
    wake(NULL);
}

// the audio thread takes p (and stops the plugin it had); false if it did not in time (jack
// not running): the old plugin must then not be unloaded
static bool audio_use(rack_host_t *p) {
    atomic_store(&audio_plug, p);
    for (int i = 0; i < 200; i++) {
        if (atomic_load(&audio_seen) == p) {
            return true;
        }
        usleep(5000);
    }
    fprintf(stderr, RACK ": the audio thread did not answer\n");
    return false;
}

//--- files

static void ensure_dirs(void) {
    char d[2400];
    mkdir(rack_dir, 0700);
    snprintf(d, sizeof d, "%s/state", rack_dir);
    mkdir(d, 0700);
}

static void state_path(const char *id, char *buf, size_t n) {
    char safe[256];
    size_t j = 0;
    for (size_t i = 0; id[i] && j < sizeof safe - 1; i++) {
        char c = id[i];
        safe[j++] = (c == '/' || c == '\\' || (c == '.' && i == 0)) ? '_' : c;
    }
    safe[j] = '\0';
    snprintf(buf, n, "%s/state/%s", rack_dir, safe);
}

// whole file, or NULL
static uint8_t *read_file(const char *path, size_t *size) {
    FILE *f = fopen(path, "rb");
    if (f == NULL) {
        return NULL;
    }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *d = n > 0 ? malloc((size_t)n) : NULL;
    if (d != NULL && fread(d, 1, (size_t)n, f) != (size_t)n) {
        free(d);
        d = NULL;
    }
    fclose(f);
    *size = d ? (size_t)n : 0;
    return d;
}

// written whole or not at all (a new file, renamed over the old one)
static bool write_file(const char *path, const void *data, size_t size) {
    char tmp[4200];
    snprintf(tmp, sizeof tmp, "%s.new", path);
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) {
        return false;
    }
    bool ok = write(fd, data, size) == (ssize_t)size;
    ok = close(fd) == 0 && ok;
    if (ok) {
        ok = rename(tmp, path) == 0;
    } else {
        unlink(tmp);
    }
    return ok;
}

//--- the plugin

static rack_host_t *plug = NULL;
static char plug_path[4096];
static char last_error[512];
static double save_due = 0; // 0: nothing to save

static void save_state(void) {
    save_due = 0;
    if (plug == NULL) {
        return;
    }
    uint8_t *data = NULL;
    size_t size = 0;
    if (rack_host_save_state(plug, &data, &size)) {
        char p[2600];
        state_path(rack_host_id(plug), p, sizeof p);
        if (!write_file(p, data, size)) {
            fprintf(stderr, RACK ": cannot save the state of %s\n", rack_host_name(plug));
        }
        free(data);
    }
}

// <rack>/running: the plugin is loaded. written when it is loaded, removed before it is
// unloaded and when the host stops as it should. still there at the start: the plugin took
// the host down last time, so it is not loaded again by itself
static void set_running(const char *id) {
    char p[2400];
    snprintf(p, sizeof p, "%s/running", rack_dir);
    if (id == NULL) {
        unlink(p);
        return;
    }
    write_file(p, id, strlen(id));
}

static void set_current(const char *path, const char *id) {
    char p[2400];
    snprintf(p, sizeof p, "%s/current", rack_dir);
    if (path == NULL) {
        unlink(p);
        return;
    }
    char line[4400];
    int n = snprintf(line, sizeof line, "%s\t%s\n", path, id);
    write_file(p, line, (size_t)n);
}

// X11: our window, which the plugin's sits in
static Display *dpy = NULL;
static Window win = 0;
static Atom wm_delete;
static uint32_t win_w, win_h;

// any X error, the plugin's included: said, never the end of the host (Xlib's own handler
// exits). plugins may set a handler of their own: this one is set again after each change
static int x_error(Display *d, XErrorEvent *e) {
    char text[200];
    XGetErrorText(d, e->error_code, text, sizeof text);
    fprintf(stderr, RACK ": X error (request %d): %s\n", e->request_code, text);
    return 0;
}

// the window closed: the plugin's window only hidden (made again, some plugins fail)
static void hide_gui(void) {
    if (plug != NULL && rack_host_gui_is_open(plug)) {
        rack_host_gui_hide(plug);
        save_state(); // a patch picked in the window
    }
    if (win != 0) {
        XUnmapWindow(dpy, win);
        XFlush(dpy);
    }
    XSetErrorHandler(x_error);
}

// the plugin's window gone, then ours (unload, the end)
static void close_gui(void) {
    if (plug != NULL && rack_host_gui_is_made(plug)) {
        bool shown = rack_host_gui_is_open(plug);
        rack_host_gui_close(plug);
        if (shown) {
            save_state();
        }
    }
    if (win != 0) {
        XDestroyWindow(dpy, win);
        win = 0;
        XFlush(dpy);
    }
    if (dpy != NULL) {
        XSetErrorHandler(x_error);
    }
}

static void fix_size(uint32_t w, uint32_t h, bool resizable) {
    XSizeHints *hints = XAllocSizeHints();
    if (hints == NULL) {
        return;
    }
    if (!resizable) {
        hints->flags = PMinSize | PMaxSize;
        hints->min_width = hints->max_width = (int)w;
        hints->min_height = hints->max_height = (int)h;
    }
    XSetWMNormalHints(dpy, win, hints);
    XFree(hints);
}

static bool open_gui(void) {
    if (plug == NULL) {
        return false;
    }
    if (rack_host_gui_is_open(plug)) {
        return true;
    }
    // made before: shown again in the same window
    if (win != 0 && rack_host_gui_is_made(plug)) {
        uint32_t w = 0, h = 0;
        bool ok = rack_host_gui_open(plug, (unsigned long)win, &w, &h);
        XSetErrorHandler(x_error);
        if (!ok) {
            close_gui();
            snprintf(last_error, sizeof last_error, "%s's window does not open", rack_host_name(plug));
            return false;
        }
        XMapRaised(dpy, win);
        XFlush(dpy);
        return true;
    }
    if (!rack_host_gui_supported(plug)) {
        snprintf(last_error, sizeof last_error, "%s has no window here", rack_host_name(plug));
        return false;
    }
    if (dpy == NULL) {
        dpy = XOpenDisplay(NULL);
        if (dpy == NULL) {
            snprintf(last_error, sizeof last_error, "no display for the plugin's window");
            return false;
        }
        wm_delete = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    }
    win = XCreateSimpleWindow(dpy, DefaultRootWindow(dpy), 0, 0, 640, 400, 0, 0, 0);
    // the title: UTF-8 in _NET_WM_NAME (what desktops show), and a plain one in WM_NAME
    // (Latin-1 by definition) for window managers without it
    char title[512];
    snprintf(title, sizeof title, "%s · Zyxdrasil", rack_host_name(plug));
    Atom utf8 = XInternAtom(dpy, "UTF8_STRING", False);
    XChangeProperty(dpy, win, XInternAtom(dpy, "_NET_WM_NAME", False), utf8, 8, PropModeReplace,
                    (const unsigned char *)title, (int)strlen(title));
    XChangeProperty(dpy, win, XInternAtom(dpy, "_NET_WM_ICON_NAME", False), utf8, 8, PropModeReplace,
                    (const unsigned char *)title, (int)strlen(title));
    snprintf(title, sizeof title, "%s - Zyxdrasil", rack_host_name(plug));
    XStoreName(dpy, win, title);
    XClassHint *cls = XAllocClassHint();
    if (cls != NULL) {
        cls->res_name = (char *)"zyxdrasil-plugin";
        cls->res_class = (char *)"Zyxdrasil";
        XSetClassHint(dpy, win, cls);
        XFree(cls);
    }
    XSetWMProtocols(dpy, win, &wm_delete, 1);
    XSelectInput(dpy, win, StructureNotifyMask);
    uint32_t w = 0, h = 0;
    bool opened = rack_host_gui_open(plug, (unsigned long)win, &w, &h);
    XSetErrorHandler(x_error);
    if (!opened) {
        XDestroyWindow(dpy, win);
        win = 0;
        snprintf(last_error, sizeof last_error, "%s's window does not open", rack_host_name(plug));
        return false;
    }
    win_w = w;
    win_h = h;
    XResizeWindow(dpy, win, w, h);
    fix_size(w, h, rack_host_gui_can_resize(plug));
    XMapRaised(dpy, win);
    XFlush(dpy);
    return true;
}

static void unload(void) {
    if (plug == NULL) {
        return;
    }
    close_gui();
    save_state();
    set_running(NULL);
    if (audio_use(NULL)) {
        rack_host_unload(plug);
    }
    plug = NULL;
    plug_path[0] = '\0';
    XSetErrorHandler(x_error);
}

// the block size the plugin is told to expect (its max_frames): the audio buffer chosen in
// SYSTEM > AUDIO (PIPEWIRE_QUANTUM, "<frames>/<rate>", from linux/zyxdrasil.sh), else jack's.
// some plugins keep a whole block of that size as their latency (Osirus, OsTIrus: about
// 90 ms at 4096), so it must be the real one. larger jack blocks are split into pieces
static uint32_t plugin_block(void) {
    uint32_t n = 0;
    const char *q = getenv("PIPEWIRE_QUANTUM");
    if (q != NULL) {
        n = (uint32_t)strtoul(q, NULL, 10);
    }
    if (n == 0 && jack != NULL) {
        n = jack_get_buffer_size(jack);
    }
    if (n == 0) {
        n = 1024;
    }
    return n < MIN_FRAMES ? MIN_FRAMES : n > MAX_FRAMES ? MAX_FRAMES : n;
}

static bool load(const char *path, const char *id) {
    unload();
    last_error[0] = '\0';
    rack_env_t env = {NULL, wake};
    double rate = jack ? jack_get_sample_rate(jack) : 48000;
    uint32_t block = plugin_block();
    rack_host_t *h = rack_host_load(path, id, rate, block, &env, last_error, sizeof last_error);
    if (h == NULL) {
        fprintf(stderr, RACK ": %s\n", last_error);
        return false;
    }
    char p[2600];
    size_t size = 0;
    state_path(rack_host_id(h), p, sizeof p);
    uint8_t *data = read_file(p, &size);
    if (data != NULL) {
        if (!rack_host_load_state(h, data, size)) {
            fprintf(stderr, RACK ": %s did not take its saved state\n", rack_host_name(h));
        }
        free(data);
    }
    plug = h;
    snprintf(plug_path, sizeof plug_path, "%s", path);
    set_running(rack_host_id(h));
    XSetErrorHandler(x_error);
    audio_use(plug);
    set_current(path, rack_host_id(h));
    fprintf(stderr, RACK ": playing %s (%s), blocks of %u frames\n", rack_host_name(h), path, block);
    return true;
}

//--- matron

static int listen_fd = -1, client_fd = -1;

static void send_msg(const char *msg) {
    if (client_fd >= 0 && send(client_fd, msg, strlen(msg), MSG_NOSIGNAL | MSG_DONTWAIT) < 0) {
        close(client_fd);
        client_fd = -1;
    }
}

// tabs and newlines would split a field
static void clean(char *s) {
    for (; *s; s++) {
        if (*s == '\t' || *s == '\n') {
            *s = ' ';
        }
    }
}

static void send_status(void) {
    char name[256] = "", err[512];
    if (plug != NULL) {
        snprintf(name, sizeof name, "%s", rack_host_name(plug));
    }
    snprintf(err, sizeof err, "%s", last_error);
    clean(name);
    clean(err);
    char msg[1024];
    snprintf(msg, sizeof msg, "status\t%d\t%s\t%d\t%d\t%s", plug != NULL, name,
             plug != NULL && rack_host_gui_is_open(plug), plug != NULL && rack_host_gui_supported(plug), err);
    send_msg(msg);
}

static pid_t scan_pid = 0;

static void start_scan(void) {
    if (scan_pid > 0) {
        return;
    }
    char out[2400];
    snprintf(out, sizeof out, "%s/%s.new", rack_dir, RACK_LIST);
    pid_t pid = fork();
    if (pid == 0) {
        execl(self_path, RACK, "--scan", out, (char *)NULL);
        _exit(127);
    }
    scan_pid = pid > 0 ? pid : 0;
}

static void scan_done(void) {
    int st;
    if (scan_pid <= 0 || waitpid(scan_pid, &st, WNOHANG) != scan_pid) {
        return;
    }
    scan_pid = 0;
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, RACK ": the plugin scan stopped early (a plugin crashed while it was looked at)\n");
    }
    char from[2400], to[2400];
    snprintf(from, sizeof from, "%s/%s.new", rack_dir, RACK_LIST);
    snprintf(to, sizeof to, "%s/%s", rack_dir, RACK_LIST);
    rename(from, to);
    send_msg("list");
}

static void command(char *msg) {
    char *f[4] = {NULL, NULL, NULL, NULL};
    int n = 0;
    for (char *s = strtok(msg, "\t"); s != NULL && n < 4; s = strtok(NULL, "\t")) {
        f[n++] = s;
    }
    if (n == 0) {
        return;
    }
    if (strcmp(f[0], "load") == 0 && n >= 2) {
        load(f[1], n >= 3 ? f[2] : NULL);
    } else if (strcmp(f[0], "unload") == 0) {
        unload();
        set_current(NULL, NULL);
        last_error[0] = '\0';
    } else if (strcmp(f[0], "gui") == 0) {
        bool open = plug != NULL && rack_host_gui_is_open(plug);
        bool want = n >= 2 ? strcmp(f[1], "1") == 0 : !open;
        last_error[0] = '\0';
        if (want && !open) {
            open_gui();
        } else if (!want && open) {
            hide_gui();
        }
    } else if (strcmp(f[0], "scan") == 0) {
        start_scan();
        return;
    }
    send_status();
}

static void listen_socket(void) {
    struct sockaddr_un a;
    memset(&a, 0, sizeof a);
    a.sun_family = AF_UNIX;
    if (snprintf(a.sun_path, sizeof a.sun_path, "%s/%s", home, RACK_SOCKET) >= (int)sizeof a.sun_path) {
        fprintf(stderr, RACK ": the Zyxdrasil home's path is too long for the control socket\n");
        return;
    }
    unlink(a.sun_path);
    listen_fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    mode_t old = umask(077); // this user only
    if (listen_fd < 0 || bind(listen_fd, (struct sockaddr *)&a, sizeof a) != 0 || listen(listen_fd, 2) != 0) {
        fprintf(stderr, RACK ": no control socket: %s\n", strerror(errno));
        if (listen_fd >= 0) {
            close(listen_fd);
        }
        listen_fd = -1;
    }
    umask(old);
}

//--- the scan (plugin_rack --scan)

static void on_found(void *ctx, const char *path, const char *id, const char *name, const char *vendor) {
    FILE *f = ctx;
    char n[256], v[256], p[4096], i[256];
    snprintf(n, sizeof n, "%s", name);
    snprintf(v, sizeof v, "%s", vendor);
    snprintf(p, sizeof p, "%s", path);
    snprintf(i, sizeof i, "%s", id);
    clean(n);
    clean(v);
    clean(p);
    clean(i);
    fprintf(f, "%s\t%s\t%s\t%s\n", n, v, p, i);
    fflush(f); // what was found before a plugin crashes the scan
}

static int scan_main(const char *out) {
    // silence: plugins print while they start
    int nul = open("/dev/null", O_WRONLY);
    if (nul >= 0) {
        dup2(nul, STDOUT_FILENO);
    }
    umask(077); // the list names what is installed: this user only, as the host's other files
    FILE *f = fopen(out, "w");
    if (f == NULL) {
        return 1;
    }
    const char *user = getenv("HOME");
    char user_clap[4096];
    snprintf(user_clap, sizeof user_clap, "%s/.clap", user ? user : "/nonexistent");
    const char *dirs[16] = {user_clap, "/usr/lib/clap", "/usr/local/lib/clap"};
    int n = 3;
    // CLAP_PATH: more folders, as the CLAP spec has it
    char *cp = getenv("CLAP_PATH") ? strdup(getenv("CLAP_PATH")) : NULL;
    for (char *s = cp ? strtok(cp, ":") : NULL; s != NULL && n < 16; s = strtok(NULL, ":")) {
        dirs[n++] = s;
    }
    rack_scan(dirs, n, "Zyxdrasil.clap", on_found, f);
    fclose(f);
    return 0;
}

//--- main

int main(int argc, char **argv) {
    ssize_t sl = readlink("/proc/self/exe", self_path, sizeof self_path - 1);
    self_path[sl > 0 ? sl : 0] = '\0';
    if (argc == 3 && strcmp(argv[1], "--scan") == 0) {
        return scan_main(argv[2]);
    }
    const char *nh = getenv("NORNS_HOME");
    if (nh == NULL || nh[0] == '\0') {
        fprintf(stderr, RACK ": NORNS_HOME is not set (linux/zyxdrasil.sh sets it)\n");
        return 1;
    }
    snprintf(home, sizeof home, "%s", nh);
    snprintf(rack_dir, sizeof rack_dir, "%s/%s", home, RACK_DIR);
    ensure_dirs();

    if (pipe2(wake_pipe, O_NONBLOCK | O_CLOEXEC) != 0) {
        return 1;
    }
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = on_signal;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);
    XInitThreads(); // plugins drive X11 from threads of their own
    XSetErrorHandler(x_error);

    jack = jack_client_open("zyxdrasil-rack", JackNoStartServer, NULL);
    if (jack == NULL) {
        fprintf(stderr, RACK ": no jack server\n");
        return 1;
    }
    out_port[0] = jack_port_register(jack, "out_1", JACK_DEFAULT_AUDIO_TYPE, JackPortIsOutput, 0);
    out_port[1] = jack_port_register(jack, "out_2", JACK_DEFAULT_AUDIO_TYPE, JackPortIsOutput, 0);
    jack_set_process_callback(jack, process, NULL);
    jack_on_shutdown(jack, on_jack_shutdown, NULL);
    if (jack_activate(jack) != 0) {
        fprintf(stderr, RACK ": jack does not start the rack\n");
        return 1;
    }
    pthread_t midi;
    pthread_create(&midi, NULL, midi_thread, NULL);
    listen_socket();

    // the plugin of last time
    char cur[2400];
    snprintf(cur, sizeof cur, "%s/current", rack_dir);
    size_t cs = 0;
    char *line = (char *)read_file(cur, &cs);
    if (line != NULL) {
        line = realloc(line, cs + 1);
        line[cs] = '\0';
        char *nl = strchr(line, '\n');
        if (nl) {
            *nl = '\0';
        }
        char *tab = strchr(line, '\t');
        char run[2400];
        snprintf(run, sizeof run, "%s/running", rack_dir);
        size_t rs = 0;
        char *was = (char *)read_file(run, &rs);
        if (tab && was != NULL) {
            // it took the host down last time: picked again in SYSTEM > PLUGIN, or not
            *tab = '\0';
            const char *base = strrchr(line, '/');
            base = base ? base + 1 : line;
            int len = (int)strlen(base);
            if (len > 5 && strcmp(base + len - 5, ".clap") == 0) {
                len -= 5;
            }
            snprintf(last_error, sizeof last_error, "%.*s crashed: pick again", len, base);
            fprintf(stderr, RACK ": %s stopped the plugin host last time, not loaded\n", line);
            set_running(NULL);
        } else if (tab) {
            *tab = '\0';
            load(line, tab + 1);
        }
        free(was);
        free(line);
    }
    start_scan();
    fprintf(stderr, RACK ": ready (%s)\n", plug ? rack_host_name(plug) : "no plugin");

    while (!quit) {
        struct pollfd fds[48];
        int n = 0;
        fds[n].fd = wake_pipe[0];
        fds[n++].events = POLLIN;
        int i_listen = -1, i_client = -1, i_x = -1;
        if (listen_fd >= 0) {
            i_listen = n;
            fds[n].fd = listen_fd;
            fds[n++].events = POLLIN;
        }
        if (client_fd >= 0) {
            i_client = n;
            fds[n].fd = client_fd;
            fds[n++].events = POLLIN;
        }
        if (dpy != NULL) {
            i_x = n;
            fds[n].fd = ConnectionNumber(dpy);
            fds[n++].events = POLLIN;
        }
        int first_plug = n;
        if (plug != NULL) {
            n += rack_host_poll_fds(plug, fds + n, 48 - n);
        }
        int timeout = plug ? rack_host_timeout_ms(plug) : -1;
        if (scan_pid > 0 && (timeout < 0 || timeout > 200)) {
            timeout = 200;
        }
        if (save_due > 0) {
            int t = (int)((save_due - now_s()) * 1000) + 1;
            if (t < 0) {
                t = 0;
            }
            if (timeout < 0 || t < timeout) {
                timeout = t;
            }
        }
        if (dpy != NULL && XPending(dpy) > 0) {
            timeout = 0;
        }
        for (int i = 0; i < n; i++) {
            fds[i].revents = 0;
        }
        poll(fds, (nfds_t)n, timeout);

        char buf[256];
        while (read(wake_pipe[0], buf, sizeof buf) > 0) {
        }
        if (i_listen >= 0 && (fds[i_listen].revents & POLLIN)) {
            int c = accept4(listen_fd, NULL, NULL, SOCK_CLOEXEC);
            if (c >= 0) {
                if (client_fd >= 0) {
                    close(client_fd);
                }
                client_fd = c;
                send_status();
            }
        }
        if (i_client >= 0 && fds[i_client].revents) {
            char msg[RACK_MSG_MAX];
            ssize_t got = recv(client_fd, msg, sizeof msg - 1, MSG_DONTWAIT);
            if (got > 0) {
                msg[got] = '\0';
                command(msg);
            } else if (got == 0 || (errno != EAGAIN && errno != EWOULDBLOCK)) {
                close(client_fd);
                client_fd = -1;
            }
        }
        if (dpy != NULL) {
            while (XPending(dpy) > 0) {
                XEvent e;
                XNextEvent(dpy, &e);
                if (win != 0 && e.type == ClientMessage && e.xclient.window == win &&
                    (Atom)e.xclient.data.l[0] == wm_delete) {
                    hide_gui();
                    send_status();
                } else if (win != 0 && e.type == ConfigureNotify && e.xconfigure.window == win && plug != NULL &&
                           ((uint32_t)e.xconfigure.width != win_w || (uint32_t)e.xconfigure.height != win_h)) {
                    uint32_t w = (uint32_t)e.xconfigure.width, h = (uint32_t)e.xconfigure.height;
                    rack_host_gui_resized(plug, &w, &h);
                    win_w = (uint32_t)e.xconfigure.width;
                    win_h = (uint32_t)e.xconfigure.height;
                    if (w != win_w || h != win_h) {
                        XResizeWindow(dpy, win, w, h);
                    }
                }
            }
        }
        if (plug != NULL) {
            (void)i_x;
            rack_host_dispatch(plug, fds + first_plug, n - first_plug);
            if (rack_host_main(plug)) {
                if (audio_use(NULL)) {
                    rack_host_restart(plug);
                }
                audio_use(plug);
            }
            uint32_t w, h;
            if (win != 0 && rack_host_gui_take_resize(plug, &w, &h)) {
                win_w = w;
                win_h = h;
                fix_size(w, h, rack_host_gui_can_resize(plug));
                XResizeWindow(dpy, win, w, h);
                XFlush(dpy);
            }
            bool destroyed = false;
            if (rack_host_gui_take_closed(plug, &destroyed)) {
                if (destroyed) {
                    close_gui();
                } else {
                    hide_gui();
                }
                send_status();
            }
            if (rack_host_state_dirty(plug) && save_due == 0) {
                save_due = now_s() + SAVE_DELAY;
            }
        }
        if (save_due > 0 && now_s() >= save_due) {
            save_state();
        }
        scan_done();
    }

    fprintf(stderr, RACK ": stopping\n");
    if (plug != NULL) {
        close_gui();
        save_state();
        // a plugin that crashes while it is unloaded here is loaded again next time
        set_running(NULL);
        if (audio_use(NULL)) {
            rack_host_unload(plug);
        }
        plug = NULL;
    }
    jack_client_close(jack);
    if (listen_fd >= 0) {
        char p[2200];
        snprintf(p, sizeof p, "%s/%s", home, RACK_SOCKET);
        unlink(p);
    }
    if (scan_pid > 0) {
        kill(scan_pid, SIGKILL);
    }
    return 0;
}
