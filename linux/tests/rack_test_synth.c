/*
 * rack_test_synth.c: a tiny CLAP instrument for linux/tests/rack_host_test.c. a sine at the
 * last MIDI (or CLAP) note held; its state is that note and a counter; it registers a timer
 * with the host and counts the ticks. built with -DCRASH_WHEN='"load"' (or '"play"') it
 * crashes (SIGSEGV) as it loads (or once it plays), as a plugin that takes the host down
 * does. built as a shared object, the way a .clap file is:
 *
 *   cc -shared -fPIC -I third-party/clap/include linux/tests/rack_test_synth.c -lm -o test.clap
 */

#include <math.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>

#include <clap/clap.h>

typedef struct {
    clap_plugin_t plugin;
    const clap_host_t *host;
    double rate, phase;
    int note;      // held, -1 none
    int last_note; // saved in the state
    int timer_ticks;
    clap_id timer;
} synth_t;

static const char *const features[] = {CLAP_PLUGIN_FEATURE_INSTRUMENT, NULL};
static const clap_plugin_descriptor_t desc = {
    CLAP_VERSION_INIT, "org.zyxdrasil.test-synth", "Test Synth", "Zyxdrasil tests", "", "", "", "1", "", features};

static synth_t *of(const clap_plugin_t *p) {
    return (synth_t *)p->plugin_data;
}

static uint32_t ap_count(const clap_plugin_t *p, bool is_input) {
    (void)p;
    return is_input ? 0 : 1;
}
static bool ap_get(const clap_plugin_t *p, uint32_t index, bool is_input, clap_audio_port_info_t *info) {
    (void)p;
    if (is_input || index > 0) return false;
    memset(info, 0, sizeof *info);
    info->id = 0;
    strcpy(info->name, "out");
    info->flags = CLAP_AUDIO_PORT_IS_MAIN;
    info->channel_count = 2;
    info->port_type = CLAP_PORT_STEREO;
    info->in_place_pair = CLAP_INVALID_ID;
    return true;
}
static const clap_plugin_audio_ports_t audio_ports = {ap_count, ap_get};

static uint32_t np_count(const clap_plugin_t *p, bool is_input) {
    (void)p;
    return is_input ? 1 : 0;
}
static bool np_get(const clap_plugin_t *p, uint32_t index, bool is_input, clap_note_port_info_t *info) {
    (void)p;
    if (!is_input || index > 0) return false;
    memset(info, 0, sizeof *info);
    info->supported_dialects = CLAP_NOTE_DIALECT_MIDI | CLAP_NOTE_DIALECT_CLAP;
    info->preferred_dialect = CLAP_NOTE_DIALECT_MIDI;
    strcpy(info->name, "notes");
    return true;
}
static const clap_plugin_note_ports_t note_ports = {np_count, np_get};

static bool st_save(const clap_plugin_t *p, const clap_ostream_t *s) {
    int v[2] = {of(p)->last_note, of(p)->timer_ticks};
    return s->write(s, v, sizeof v) == (int64_t)sizeof v;
}
static bool st_load(const clap_plugin_t *p, const clap_istream_t *s) {
    int v[2];
    if (s->read(s, v, sizeof v) != (int64_t)sizeof v) return false;
    of(p)->last_note = v[0];
    return true;
}
static const clap_plugin_state_t state = {st_save, st_load};

static void on_timer(const clap_plugin_t *p, clap_id id) {
    if (id == of(p)->timer) of(p)->timer_ticks++;
}
static const clap_plugin_timer_support_t timer_support = {on_timer};

// built to crash `when`: crash, as a bad plugin would
static void crash_if(const char *when) {
#ifdef CRASH_WHEN
    if (strcmp(CRASH_WHEN, when) == 0) {
        raise(SIGSEGV);
    }
#else
    (void)when;
#endif
}

static bool init(const clap_plugin_t *p) {
    synth_t *s = of(p);
    crash_if("load");
    s->note = -1;
    s->last_note = -1;
    s->timer = CLAP_INVALID_ID;
    const clap_host_timer_support_t *t = s->host->get_extension(s->host, CLAP_EXT_TIMER_SUPPORT);
    if (t != NULL) t->register_timer(s->host, 10, &s->timer);
    return true;
}
static void destroy(const clap_plugin_t *p) {
    free(of(p));
}
static bool activate(const clap_plugin_t *p, double rate, uint32_t min, uint32_t max) {
    (void)min;
    (void)max;
    of(p)->rate = rate;
    return true;
}
static void deactivate(const clap_plugin_t *p) {
    (void)p;
}
static bool start_processing(const clap_plugin_t *p) {
    (void)p;
    return true;
}
static void stop_processing(const clap_plugin_t *p) {
    (void)p;
}
static void reset(const clap_plugin_t *p) {
    (void)p;
}

static void note(synth_t *s, int key, bool on) {
    if (on) {
        s->note = key;
        s->last_note = key;
    } else if (s->note == key) {
        s->note = -1;
    }
}

static clap_process_status process(const clap_plugin_t *p, const clap_process_t *pr) {
    synth_t *s = of(p);
    crash_if("play");
    for (uint32_t i = 0; i < pr->in_events->size(pr->in_events); i++) {
        const clap_event_header_t *h = pr->in_events->get(pr->in_events, i);
        if (h->space_id != CLAP_CORE_EVENT_SPACE_ID) continue;
        if (h->type == CLAP_EVENT_MIDI) {
            const clap_event_midi_t *m = (const clap_event_midi_t *)h;
            int st = m->data[0] & 0xf0;
            if (st == 0x90) note(s, m->data[1], m->data[2] > 0);
            if (st == 0x80) note(s, m->data[1], false);
        } else if (h->type == CLAP_EVENT_NOTE_ON || h->type == CLAP_EVENT_NOTE_OFF) {
            const clap_event_note_t *n = (const clap_event_note_t *)h;
            note(s, n->key, h->type == CLAP_EVENT_NOTE_ON);
        }
    }
    float *l = pr->audio_outputs[0].data32[0], *r = pr->audio_outputs[0].data32[1];
    double f = s->note >= 0 ? 440.0 * pow(2.0, (s->note - 69) / 12.0) : 0;
    for (uint32_t i = 0; i < pr->frames_count; i++) {
        float v = 0;
        if (s->note >= 0) {
            v = (float)(0.5 * sin(s->phase));
            s->phase += 2 * M_PI * f / s->rate;
        }
        l[i] = r[i] = v;
    }
    return CLAP_PROCESS_CONTINUE;
}

static const void *get_extension(const clap_plugin_t *p, const char *id) {
    (void)p;
    if (strcmp(id, CLAP_EXT_AUDIO_PORTS) == 0) return &audio_ports;
    if (strcmp(id, CLAP_EXT_NOTE_PORTS) == 0) return &note_ports;
    if (strcmp(id, CLAP_EXT_STATE) == 0) return &state;
    if (strcmp(id, CLAP_EXT_TIMER_SUPPORT) == 0) return &timer_support;
    return NULL;
}
static void on_main_thread(const clap_plugin_t *p) {
    (void)p;
}

static const clap_plugin_t *create(const clap_plugin_factory_t *f, const clap_host_t *host, const char *id) {
    (void)f;
    if (strcmp(id, desc.id) != 0) return NULL;
    synth_t *s = calloc(1, sizeof *s);
    s->host = host;
    s->plugin.desc = &desc;
    s->plugin.plugin_data = s;
    s->plugin.init = init;
    s->plugin.destroy = destroy;
    s->plugin.activate = activate;
    s->plugin.deactivate = deactivate;
    s->plugin.start_processing = start_processing;
    s->plugin.stop_processing = stop_processing;
    s->plugin.reset = reset;
    s->plugin.process = process;
    s->plugin.get_extension = get_extension;
    s->plugin.on_main_thread = on_main_thread;
    return &s->plugin;
}
static uint32_t count(const clap_plugin_factory_t *f) {
    (void)f;
    return 1;
}
static const clap_plugin_descriptor_t *get_desc(const clap_plugin_factory_t *f, uint32_t i) {
    (void)f;
    return i == 0 ? &desc : NULL;
}
static const clap_plugin_factory_t factory = {count, get_desc, create};

static bool entry_init(const char *path) {
    (void)path;
    return true;
}
static void entry_deinit(void) {
}
static const void *entry_factory(const char *id) {
    return strcmp(id, CLAP_PLUGIN_FACTORY_ID) == 0 ? &factory : NULL;
}

CLAP_EXPORT const clap_plugin_entry_t clap_entry = {CLAP_VERSION_INIT, entry_init, entry_deinit, entry_factory};
