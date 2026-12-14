/*
 * rack_host.c: one CLAP plugin, hosted (rack_host.h).
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dirent.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

#include <clap/clap.h>

#include "rack_host.h"

_Thread_local bool rack_on_audio_thread = false;

#define MAX_TIMERS 32
#define MAX_FDS 32
#define MAX_PORTS 8
#define MAX_EVENTS 512

typedef struct {
    clap_id id;
    uint32_t period_ms;
    double due; // seconds, monotonic
} timer_t_;

typedef struct {
    int fd;
    clap_posix_fd_flags_t flags;
} fd_t;

typedef union {
    clap_event_header_t header;
    clap_event_midi_t midi;
    clap_event_note_t note;
} event_t;

typedef struct {
    uint32_t channels;
    float **chan; // channels x max_frames
} port_buf_t;

struct rack_host {
    clap_host_t host;
    rack_env_t env;
    pthread_t main_thread;

    void *lib;
    const clap_plugin_entry_t *entry;
    const clap_plugin_t *plugin;
    char name[256];
    char id[256];

    const clap_plugin_audio_ports_t *audio_ports;
    const clap_plugin_note_ports_t *note_ports;
    const clap_plugin_state_t *state;
    const clap_plugin_gui_t *gui;
    const clap_plugin_timer_support_t *timer_support;
    const clap_plugin_posix_fd_support_t *fd_support;

    double sample_rate;
    uint32_t max_frames;
    bool active;
    bool processing; // audio thread only
    uint64_t steady_time;
    bool midi_dialect; // the plugin takes MIDI; else notes are sent as CLAP notes

    clap_audio_buffer_t in_bufs[MAX_PORTS], out_bufs[MAX_PORTS];
    port_buf_t in_ports[MAX_PORTS], out_ports[MAX_PORTS];
    uint32_t n_in, n_out, main_out;

    event_t events[MAX_EVENTS];
    uint32_t n_events;

    atomic_bool want_callback;
    atomic_bool want_restart;
    atomic_bool state_dirty;
    atomic_bool gui_closed, gui_destroyed;
    atomic_uint resize_w, resize_h; // 0: none asked
    bool gui_made, gui_open;

    timer_t_ timers[MAX_TIMERS];
    int n_timers;
    clap_id next_timer;
    fd_t fds[MAX_FDS];
    int n_fds;
};

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static rack_host_t *of(const clap_host_t *host) {
    return (rack_host_t *)host->host_data;
}

static void wake(rack_host_t *h) {
    if (h->env.wake != NULL) {
        h->env.wake(h->env.ctx);
    }
}

//--- the host's extensions

static void h_log(const clap_host_t *host, clap_log_severity severity, const char *msg) {
    static const char *const sev[] = {"debug", "info", "warning", "error", "fatal", "host misbehaving",
                                      "plugin misbehaving"};
    const char *s = severity >= 0 && severity <= 6 ? sev[severity] : "log";
    fprintf(stderr, "plugin_rack: %s (%s): %s\n", of(host)->name[0] ? of(host)->name : "plugin", s, msg);
}
static const clap_host_log_t ext_log = {h_log};

static bool h_is_main(const clap_host_t *host) {
    return pthread_equal(pthread_self(), of(host)->main_thread);
}
static bool h_is_audio(const clap_host_t *host) {
    (void)host;
    return rack_on_audio_thread;
}
static const clap_host_thread_check_t ext_thread_check = {h_is_main, h_is_audio};

static void h_hints_changed(const clap_host_t *host) {
    (void)host;
}
static bool h_request_resize(const clap_host_t *host, uint32_t w, uint32_t ht) {
    rack_host_t *h = of(host);
    atomic_store(&h->resize_h, ht);
    atomic_store(&h->resize_w, w);
    wake(h);
    return true;
}
static bool h_request_show(const clap_host_t *host) {
    (void)host;
    return false;
}
static bool h_request_hide(const clap_host_t *host) {
    rack_host_t *h = of(host);
    atomic_store(&h->gui_closed, true);
    wake(h);
    return true;
}
static void h_closed(const clap_host_t *host, bool was_destroyed) {
    if (was_destroyed) {
        atomic_store(&of(host)->gui_destroyed, true);
    }
    h_request_hide(host);
}
static const clap_host_gui_t ext_gui = {h_hints_changed, h_request_resize, h_request_show, h_request_hide, h_closed};

static bool h_register_timer(const clap_host_t *host, uint32_t period_ms, clap_id *timer_id) {
    rack_host_t *h = of(host);
    if (h->n_timers >= MAX_TIMERS) {
        return false;
    }
    if (period_ms < 1) {
        period_ms = 1;
    }
    timer_t_ *t = &h->timers[h->n_timers++];
    t->id = h->next_timer++;
    t->period_ms = period_ms;
    t->due = now_s() + period_ms / 1000.0;
    *timer_id = t->id;
    return true;
}
static bool h_unregister_timer(const clap_host_t *host, clap_id timer_id) {
    rack_host_t *h = of(host);
    for (int i = 0; i < h->n_timers; i++) {
        if (h->timers[i].id == timer_id) {
            h->timers[i] = h->timers[--h->n_timers];
            return true;
        }
    }
    return false;
}
static const clap_host_timer_support_t ext_timer = {h_register_timer, h_unregister_timer};

static bool h_register_fd(const clap_host_t *host, int fd, clap_posix_fd_flags_t flags) {
    rack_host_t *h = of(host);
    for (int i = 0; i < h->n_fds; i++) {
        if (h->fds[i].fd == fd) {
            return false;
        }
    }
    if (h->n_fds >= MAX_FDS) {
        return false;
    }
    h->fds[h->n_fds].fd = fd;
    h->fds[h->n_fds].flags = flags;
    h->n_fds++;
    wake(h); // the owner polls a new set
    return true;
}
static bool h_modify_fd(const clap_host_t *host, int fd, clap_posix_fd_flags_t flags) {
    rack_host_t *h = of(host);
    for (int i = 0; i < h->n_fds; i++) {
        if (h->fds[i].fd == fd) {
            h->fds[i].flags = flags;
            wake(h);
            return true;
        }
    }
    return false;
}
static bool h_unregister_fd(const clap_host_t *host, int fd) {
    rack_host_t *h = of(host);
    for (int i = 0; i < h->n_fds; i++) {
        if (h->fds[i].fd == fd) {
            h->fds[i] = h->fds[--h->n_fds];
            return true;
        }
    }
    return false;
}
static const clap_host_posix_fd_support_t ext_fd = {h_register_fd, h_modify_fd, h_unregister_fd};

// the plugin processes all the time: nothing to flush or rescan here
static void h_params_rescan(const clap_host_t *host, clap_param_rescan_flags flags) {
    (void)host;
    (void)flags;
}
static void h_params_clear(const clap_host_t *host, clap_id param_id, clap_param_clear_flags flags) {
    (void)host;
    (void)param_id;
    (void)flags;
}
static void h_params_flush(const clap_host_t *host) {
    (void)host;
}
static const clap_host_params_t ext_params = {h_params_rescan, h_params_clear, h_params_flush};

static void h_mark_dirty(const clap_host_t *host) {
    atomic_store(&of(host)->state_dirty, true);
}
static const clap_host_state_t ext_state = {h_mark_dirty};

static void h_latency_changed(const clap_host_t *host) {
    (void)host;
}
static const clap_host_latency_t ext_latency = {h_latency_changed};

static bool h_audio_rescan_supported(const clap_host_t *host, uint32_t flag) {
    (void)host;
    (void)flag;
    return false;
}
static void h_audio_rescan(const clap_host_t *host, uint32_t flags) {
    (void)host;
    (void)flags;
}
static const clap_host_audio_ports_t ext_audio_ports = {h_audio_rescan_supported, h_audio_rescan};

static uint32_t h_note_dialects(const clap_host_t *host) {
    (void)host;
    return CLAP_NOTE_DIALECT_CLAP | CLAP_NOTE_DIALECT_MIDI;
}
static void h_note_rescan(const clap_host_t *host, uint32_t flags) {
    (void)host;
    (void)flags;
}
static const clap_host_note_ports_t ext_note_ports = {h_note_dialects, h_note_rescan};

static const void *h_get_extension(const clap_host_t *host, const char *id) {
    (void)host;
    if (strcmp(id, CLAP_EXT_LOG) == 0) return &ext_log;
    if (strcmp(id, CLAP_EXT_THREAD_CHECK) == 0) return &ext_thread_check;
    if (strcmp(id, CLAP_EXT_GUI) == 0) return &ext_gui;
    if (strcmp(id, CLAP_EXT_TIMER_SUPPORT) == 0) return &ext_timer;
    if (strcmp(id, CLAP_EXT_POSIX_FD_SUPPORT) == 0) return &ext_fd;
    if (strcmp(id, CLAP_EXT_PARAMS) == 0) return &ext_params;
    if (strcmp(id, CLAP_EXT_STATE) == 0) return &ext_state;
    if (strcmp(id, CLAP_EXT_LATENCY) == 0) return &ext_latency;
    if (strcmp(id, CLAP_EXT_AUDIO_PORTS) == 0) return &ext_audio_ports;
    if (strcmp(id, CLAP_EXT_NOTE_PORTS) == 0) return &ext_note_ports;
    return NULL;
}

static void h_request_restart(const clap_host_t *host) {
    atomic_store(&of(host)->want_restart, true);
    wake(of(host));
}
static void h_request_process(const clap_host_t *host) {
    (void)host; // processing never sleeps here
}
static void h_request_callback(const clap_host_t *host) {
    atomic_store(&of(host)->want_callback, true);
    wake(of(host));
}

//--- buffers

static void free_ports(port_buf_t *p, uint32_t n) {
    for (uint32_t i = 0; i < n; i++) {
        for (uint32_t c = 0; c < p[i].channels; c++) {
            free(p[i].chan[c]);
        }
        free(p[i].chan);
        p[i].chan = NULL;
        p[i].channels = 0;
    }
}

static bool alloc_port(port_buf_t *p, clap_audio_buffer_t *b, uint32_t channels, uint32_t frames) {
    p->channels = channels;
    p->chan = calloc(channels ? channels : 1, sizeof(float *));
    if (p->chan == NULL) {
        return false;
    }
    for (uint32_t c = 0; c < channels; c++) {
        p->chan[c] = calloc(frames, sizeof(float));
        if (p->chan[c] == NULL) {
            return false;
        }
    }
    memset(b, 0, sizeof *b);
    b->data32 = p->chan;
    b->channel_count = channels;
    return true;
}

// the audio ports as the plugin has them now; without the extension: one stereo output
static bool setup_ports(rack_host_t *h) {
    free_ports(h->in_ports, h->n_in);
    free_ports(h->out_ports, h->n_out);
    h->n_in = h->n_out = h->main_out = 0;
    for (int is_input = 1; is_input >= 0; is_input--) {
        uint32_t n = h->audio_ports ? h->audio_ports->count(h->plugin, is_input) : (is_input ? 0 : 1);
        if (n > MAX_PORTS) {
            n = MAX_PORTS;
        }
        for (uint32_t i = 0; i < n; i++) {
            clap_audio_port_info_t info;
            memset(&info, 0, sizeof info);
            info.channel_count = 2;
            info.flags = CLAP_AUDIO_PORT_IS_MAIN;
            if (h->audio_ports && !h->audio_ports->get(h->plugin, i, is_input, &info)) {
                return false;
            }
            port_buf_t *p = is_input ? &h->in_ports[i] : &h->out_ports[i];
            clap_audio_buffer_t *b = is_input ? &h->in_bufs[i] : &h->out_bufs[i];
            if (!alloc_port(p, b, info.channel_count, h->max_frames)) {
                return false;
            }
            if (!is_input && (info.flags & CLAP_AUDIO_PORT_IS_MAIN) && h->main_out == 0 && i > 0) {
                h->main_out = i;
            }
        }
        if (is_input) {
            h->n_in = n;
        } else {
            h->n_out = n;
        }
    }
    return true;
}

static bool activate(rack_host_t *h) {
    if (!setup_ports(h)) {
        return false;
    }
    // notes as MIDI when the plugin's first note input takes MIDI
    h->midi_dialect = true;
    if (h->note_ports != NULL && h->note_ports->count(h->plugin, true) > 0) {
        clap_note_port_info_t info;
        memset(&info, 0, sizeof info);
        if (h->note_ports->get(h->plugin, 0, true, &info)) {
            h->midi_dialect = (info.supported_dialects & CLAP_NOTE_DIALECT_MIDI) != 0;
        }
    }
    h->active = h->plugin->activate(h->plugin, h->sample_rate, 1, h->max_frames);
    return h->active;
}

//--- load / unload

rack_host_t *rack_host_load(const char *path, const char *id, double sample_rate, uint32_t max_frames,
                            const rack_env_t *env, char *err, size_t errn) {
    rack_host_t *h = calloc(1, sizeof *h);
    if (h == NULL) {
        snprintf(err, errn, "out of memory");
        return NULL;
    }
    h->main_thread = pthread_self();
    if (env != NULL) {
        h->env = *env;
    }
    h->sample_rate = sample_rate;
    h->max_frames = max_frames;
    h->next_timer = 1;
    clap_version_t v = CLAP_VERSION_INIT;
    h->host.clap_version = v;
    h->host.host_data = h;
    h->host.name = "Zyxdrasil";
    h->host.vendor = "Zyxdrasil";
    h->host.url = "";
    h->host.version = "1";
    h->host.get_extension = h_get_extension;
    h->host.request_restart = h_request_restart;
    h->host.request_process = h_request_process;
    h->host.request_callback = h_request_callback;

    h->lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (h->lib == NULL) {
        snprintf(err, errn, "cannot open %s: %s", path, dlerror());
        free(h);
        return NULL;
    }
    h->entry = (const clap_plugin_entry_t *)dlsym(h->lib, "clap_entry");
    if (h->entry == NULL || !clap_version_is_compatible(h->entry->clap_version) || !h->entry->init(path)) {
        snprintf(err, errn, "%s is not a CLAP plugin this host can load", path);
        dlclose(h->lib);
        free(h);
        return NULL;
    }
    const clap_plugin_factory_t *factory =
        (const clap_plugin_factory_t *)h->entry->get_factory(CLAP_PLUGIN_FACTORY_ID);
    const clap_plugin_descriptor_t *desc = NULL;
    for (uint32_t i = 0; factory != NULL && i < factory->get_plugin_count(factory); i++) {
        const clap_plugin_descriptor_t *d = factory->get_plugin_descriptor(factory, i);
        if (d != NULL && (id == NULL || id[0] == '\0' || strcmp(d->id, id) == 0)) {
            desc = d;
            break;
        }
    }
    if (desc == NULL) {
        snprintf(err, errn, "no plugin %s in %s", id ? id : "", path);
        h->entry->deinit();
        dlclose(h->lib);
        free(h);
        return NULL;
    }
    snprintf(h->name, sizeof h->name, "%s", desc->name ? desc->name : desc->id);
    snprintf(h->id, sizeof h->id, "%s", desc->id);
    h->plugin = factory->create_plugin(factory, &h->host, desc->id);
    if (h->plugin == NULL || !h->plugin->init(h->plugin)) {
        snprintf(err, errn, "%s does not start", h->name);
        if (h->plugin != NULL) {
            h->plugin->destroy(h->plugin);
        }
        h->entry->deinit();
        dlclose(h->lib);
        free(h);
        return NULL;
    }
    const clap_plugin_t *p = h->plugin;
    h->audio_ports = p->get_extension(p, CLAP_EXT_AUDIO_PORTS);
    h->note_ports = p->get_extension(p, CLAP_EXT_NOTE_PORTS);
    h->state = p->get_extension(p, CLAP_EXT_STATE);
    h->gui = p->get_extension(p, CLAP_EXT_GUI);
    h->timer_support = p->get_extension(p, CLAP_EXT_TIMER_SUPPORT);
    h->fd_support = p->get_extension(p, CLAP_EXT_POSIX_FD_SUPPORT);
    if (!activate(h)) {
        snprintf(err, errn, "%s does not activate at %.0f Hz", h->name, sample_rate);
        rack_host_unload(h);
        return NULL;
    }
    return h;
}

void rack_host_unload(rack_host_t *h) {
    if (h == NULL) {
        return;
    }
    rack_host_gui_close(h);
    if (h->active) {
        h->plugin->deactivate(h->plugin);
        h->active = false;
    }
    h->plugin->destroy(h->plugin);
    h->entry->deinit();
    dlclose(h->lib);
    free_ports(h->in_ports, h->n_in);
    free_ports(h->out_ports, h->n_out);
    free(h);
}

const char *rack_host_name(const rack_host_t *h) {
    return h->name;
}
const char *rack_host_id(const rack_host_t *h) {
    return h->id;
}

//--- audio

static uint32_t ev_size(const clap_input_events_t *list) {
    return ((const rack_host_t *)list->ctx)->n_events;
}
static const clap_event_header_t *ev_get(const clap_input_events_t *list, uint32_t index) {
    const rack_host_t *h = (const rack_host_t *)list->ctx;
    return index < h->n_events ? &h->events[index].header : NULL;
}
static bool ev_push(const clap_output_events_t *list, const clap_event_header_t *event) {
    (void)list;
    (void)event;
    return true; // the plugin's own events (MIDI out, parameter changes) are not used
}

static void add_midi(rack_host_t *h, const rack_midi_t *m) {
    if (h->n_events >= MAX_EVENTS || m->size == 0) {
        return;
    }
    event_t *e = &h->events[h->n_events];
    uint8_t status = m->data[0] & 0xf0;
    if (!h->midi_dialect && (status == 0x90 || status == 0x80) && m->size == 3) {
        bool on = status == 0x90 && m->data[2] > 0;
        memset(&e->note, 0, sizeof e->note);
        e->note.header.size = sizeof e->note;
        e->note.header.space_id = CLAP_CORE_EVENT_SPACE_ID;
        e->note.header.type = on ? CLAP_EVENT_NOTE_ON : CLAP_EVENT_NOTE_OFF;
        e->note.note_id = -1;
        e->note.port_index = 0;
        e->note.channel = m->data[0] & 0x0f;
        e->note.key = m->data[1];
        e->note.velocity = m->data[2] / 127.0;
    } else if (h->midi_dialect) {
        memset(&e->midi, 0, sizeof e->midi);
        e->midi.header.size = sizeof e->midi;
        e->midi.header.space_id = CLAP_CORE_EVENT_SPACE_ID;
        e->midi.header.type = CLAP_EVENT_MIDI;
        e->midi.port_index = 0;
        memcpy(e->midi.data, m->data, m->size);
    } else {
        return; // a CLAP-notes-only plugin: no controllers
    }
    h->n_events++;
}

static void process_block(rack_host_t *h, uint32_t frames, float *out_l, float *out_r) {
    for (uint32_t i = 0; i < h->n_in; i++) {
        for (uint32_t c = 0; c < h->in_ports[i].channels; c++) {
            memset(h->in_ports[i].chan[c], 0, frames * sizeof(float));
        }
    }
    clap_input_events_t in = {h, ev_size, ev_get};
    clap_output_events_t out = {h, ev_push};
    clap_process_t pr;
    memset(&pr, 0, sizeof pr);
    pr.steady_time = (int64_t)h->steady_time;
    pr.frames_count = frames;
    pr.audio_inputs = h->in_bufs;
    pr.audio_inputs_count = h->n_in;
    pr.audio_outputs = h->out_bufs;
    pr.audio_outputs_count = h->n_out;
    pr.in_events = &in;
    pr.out_events = &out;
    clap_process_status st = h->plugin->process(h->plugin, &pr);
    h->steady_time += frames;
    h->n_events = 0;
    if (st == CLAP_PROCESS_ERROR || h->n_out == 0 || h->out_ports[h->main_out].channels == 0) {
        memset(out_l, 0, frames * sizeof(float));
        memset(out_r, 0, frames * sizeof(float));
        return;
    }
    port_buf_t *o = &h->out_ports[h->main_out];
    memcpy(out_l, o->chan[0], frames * sizeof(float));
    memcpy(out_r, o->chan[o->channels > 1 ? 1 : 0], frames * sizeof(float));
}

void rack_host_process(rack_host_t *h, uint32_t frames, const rack_midi_t *midi, int n_midi, float *out_l,
                       float *out_r) {
    if (!h->active) {
        memset(out_l, 0, frames * sizeof(float));
        memset(out_r, 0, frames * sizeof(float));
        return;
    }
    if (!h->processing) {
        h->processing = h->plugin->start_processing(h->plugin);
        if (!h->processing) {
            memset(out_l, 0, frames * sizeof(float));
            memset(out_r, 0, frames * sizeof(float));
            return;
        }
    }
    h->n_events = 0;
    for (int i = 0; i < n_midi; i++) {
        add_midi(h, &midi[i]);
    }
    // in pieces the plugin was activated for
    uint32_t done = 0;
    while (done < frames) {
        uint32_t n = frames - done < h->max_frames ? frames - done : h->max_frames;
        process_block(h, n, out_l + done, out_r + done);
        done += n;
    }
}

void rack_host_stop_processing(rack_host_t *h) {
    if (h->processing) {
        h->plugin->stop_processing(h->plugin);
        h->processing = false;
    }
}

//--- main thread

bool rack_host_main(rack_host_t *h) {
    if (atomic_exchange(&h->want_callback, false)) {
        h->plugin->on_main_thread(h->plugin);
    }
    return atomic_load(&h->want_restart);
}

void rack_host_restart(rack_host_t *h) {
    atomic_store(&h->want_restart, false);
    if (h->active) {
        h->plugin->deactivate(h->plugin);
        h->active = false;
    }
    if (!activate(h)) {
        fprintf(stderr, "plugin_rack: %s does not activate again\n", h->name);
    }
}

//--- state

typedef struct {
    uint8_t *data;
    size_t size, cap, pos;
} membuf_t;

static int64_t os_write(const clap_ostream_t *s, const void *buf, uint64_t n) {
    membuf_t *m = (membuf_t *)s->ctx;
    if (m->size + n > m->cap) {
        size_t cap = m->cap ? m->cap : 4096;
        while (cap < m->size + n) {
            cap *= 2;
        }
        uint8_t *d = realloc(m->data, cap);
        if (d == NULL) {
            return -1;
        }
        m->data = d;
        m->cap = cap;
    }
    memcpy(m->data + m->size, buf, n);
    m->size += n;
    return (int64_t)n;
}

static int64_t is_read(const clap_istream_t *s, void *buf, uint64_t n) {
    membuf_t *m = (membuf_t *)s->ctx;
    size_t left = m->size - m->pos;
    if (n > left) {
        n = left;
    }
    memcpy(buf, m->data + m->pos, n);
    m->pos += n;
    return (int64_t)n;
}

bool rack_host_save_state(rack_host_t *h, uint8_t **data, size_t *size) {
    if (h->state == NULL) {
        return false;
    }
    membuf_t m = {0};
    clap_ostream_t s = {&m, os_write};
    if (!h->state->save(h->plugin, &s)) {
        free(m.data);
        return false;
    }
    *data = m.data;
    *size = m.size;
    return true;
}

bool rack_host_load_state(rack_host_t *h, const uint8_t *data, size_t size) {
    if (h->state == NULL) {
        return false;
    }
    membuf_t m = {(uint8_t *)data, size, size, 0};
    clap_istream_t s = {&m, is_read};
    return h->state->load(h->plugin, &s);
}

bool rack_host_state_dirty(rack_host_t *h) {
    return atomic_exchange(&h->state_dirty, false);
}

//--- the plugin's window

bool rack_host_gui_supported(rack_host_t *h) {
    return h->gui != NULL && h->gui->is_api_supported(h->plugin, CLAP_WINDOW_API_X11, false);
}

bool rack_host_gui_open(rack_host_t *h, unsigned long x11_parent, uint32_t *w, uint32_t *ht) {
    if (h->gui_open || !rack_host_gui_supported(h)) {
        return false;
    }
    if (!h->gui_made) {
        if (!h->gui->create(h->plugin, CLAP_WINDOW_API_X11, false)) {
            return false;
        }
        clap_window_t win;
        memset(&win, 0, sizeof win);
        win.api = CLAP_WINDOW_API_X11;
        win.x11 = x11_parent;
        if (!h->gui->set_parent(h->plugin, &win)) {
            h->gui->destroy(h->plugin);
            return false;
        }
        h->gui_made = true;
        atomic_store(&h->gui_destroyed, false);
    }
    *w = 640;
    *ht = 400;
    h->gui->get_size(h->plugin, w, ht);
    h->gui->show(h->plugin);
    atomic_store(&h->gui_closed, false);
    atomic_store(&h->resize_w, 0);
    h->gui_open = true;
    return true;
}

void rack_host_gui_hide(rack_host_t *h) {
    if (!h->gui_open) {
        return;
    }
    h->gui->hide(h->plugin);
    h->gui_open = false;
}

void rack_host_gui_close(rack_host_t *h) {
    rack_host_gui_hide(h);
    if (!h->gui_made) {
        return;
    }
    h->gui->destroy(h->plugin);
    h->gui_made = false;
    atomic_store(&h->gui_destroyed, false);
}

bool rack_host_gui_is_open(const rack_host_t *h) {
    return h->gui_open;
}

bool rack_host_gui_is_made(const rack_host_t *h) {
    return h->gui_made;
}

bool rack_host_gui_can_resize(rack_host_t *h) {
    return h->gui_open && h->gui->can_resize(h->plugin);
}

void rack_host_gui_resized(rack_host_t *h, uint32_t *w, uint32_t *ht) {
    if (!rack_host_gui_can_resize(h)) {
        h->gui->get_size(h->plugin, w, ht);
        return;
    }
    h->gui->adjust_size(h->plugin, w, ht);
    h->gui->set_size(h->plugin, *w, *ht);
}

bool rack_host_gui_take_resize(rack_host_t *h, uint32_t *w, uint32_t *ht) {
    uint32_t rw = atomic_exchange(&h->resize_w, 0);
    if (rw == 0) {
        return false;
    }
    *w = rw;
    *ht = atomic_load(&h->resize_h);
    return true;
}

bool rack_host_gui_take_closed(rack_host_t *h, bool *destroyed) {
    *destroyed = atomic_load(&h->gui_destroyed);
    return atomic_exchange(&h->gui_closed, false);
}

//--- timers and fds

int rack_host_poll_fds(const rack_host_t *h, struct pollfd *fds, int max) {
    int n = 0;
    for (int i = 0; i < h->n_fds && n < max; i++, n++) {
        fds[n].fd = h->fds[i].fd;
        fds[n].events = (short)(((h->fds[i].flags & CLAP_POSIX_FD_READ) ? POLLIN : 0) |
                                ((h->fds[i].flags & CLAP_POSIX_FD_WRITE) ? POLLOUT : 0));
        fds[n].revents = 0;
    }
    return n;
}

int rack_host_timeout_ms(const rack_host_t *h) {
    if (h->n_timers == 0) {
        return -1;
    }
    double t = now_s(), soonest = 1e9;
    for (int i = 0; i < h->n_timers; i++) {
        double d = h->timers[i].due - t;
        if (d < soonest) {
            soonest = d;
        }
    }
    return soonest <= 0 ? 0 : (int)(soonest * 1000.0) + 1;
}

void rack_host_dispatch(rack_host_t *h, const struct pollfd *fds, int n) {
    for (int i = 0; i < n && h->fd_support != NULL; i++) {
        if (fds[i].revents == 0) {
            continue;
        }
        clap_posix_fd_flags_t f = ((fds[i].revents & POLLIN) ? CLAP_POSIX_FD_READ : 0) |
                                  ((fds[i].revents & POLLOUT) ? CLAP_POSIX_FD_WRITE : 0) |
                                  ((fds[i].revents & (POLLERR | POLLHUP)) ? CLAP_POSIX_FD_ERROR : 0);
        h->fd_support->on_fd(h->plugin, fds[i].fd, f);
    }
    double t = now_s();
    // a timer may unregister timers while it runs: go by id
    clap_id due[MAX_TIMERS];
    int n_due = 0;
    for (int i = 0; i < h->n_timers; i++) {
        if (h->timers[i].due <= t) {
            due[n_due++] = h->timers[i].id;
            h->timers[i].due = t + h->timers[i].period_ms / 1000.0;
        }
    }
    for (int i = 0; i < n_due && h->timer_support != NULL; i++) {
        h->timer_support->on_timer(h->plugin, due[i]);
    }
}

//--- scan

static bool ends_with(const char *s, const char *end) {
    size_t a = strlen(s), b = strlen(end);
    return a >= b && strcmp(s + a - b, end) == 0;
}

static void scan_file(const char *path, rack_found_fn found, void *ctx) {
    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (lib == NULL) {
        fprintf(stderr, "plugin_rack: skipped %s: %s\n", path, dlerror());
        return;
    }
    const clap_plugin_entry_t *entry = (const clap_plugin_entry_t *)dlsym(lib, "clap_entry");
    if (entry != NULL && clap_version_is_compatible(entry->clap_version) && entry->init(path)) {
        const clap_plugin_factory_t *f = (const clap_plugin_factory_t *)entry->get_factory(CLAP_PLUGIN_FACTORY_ID);
        for (uint32_t i = 0; f != NULL && i < f->get_plugin_count(f); i++) {
            const clap_plugin_descriptor_t *d = f->get_plugin_descriptor(f, i);
            if (d != NULL && d->id != NULL) {
                found(ctx, path, d->id, d->name ? d->name : d->id, d->vendor ? d->vendor : "");
            }
        }
        entry->deinit();
    }
    dlclose(lib);
}

static void scan_dir(const char *dir, int depth, const char *skip, rack_found_fn found, void *ctx) {
    DIR *d = opendir(dir);
    if (d == NULL) {
        return;
    }
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (e->d_name[0] == '.') {
            continue;
        }
        char path[4096];
        snprintf(path, sizeof path, "%s/%s", dir, e->d_name);
        struct stat st;
        if (stat(path, &st) != 0) {
            continue;
        }
        if (S_ISREG(st.st_mode) && ends_with(e->d_name, ".clap")) {
            if (skip == NULL || strcmp(e->d_name, skip) != 0) {
                scan_file(path, found, ctx);
            }
        } else if (S_ISDIR(st.st_mode) && depth > 0) {
            scan_dir(path, depth - 1, skip, found, ctx);
        }
    }
    closedir(d);
}

void rack_scan(const char *const *dirs, int n_dirs, const char *skip, rack_found_fn found, void *ctx) {
    for (int i = 0; i < n_dirs; i++) {
        scan_dir(dirs[i], 1, skip, found, ctx);
    }
}
