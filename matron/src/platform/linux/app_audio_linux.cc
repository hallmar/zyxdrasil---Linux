/*
 * app_audio_linux.cc
 *
 * platform/linux/app_audio.h: the MIC button's SYS, every other app's sound as
 * norns' input. with PipeWire every app that plays is a jack client of its own (Firefox:
 * output_FL, output_FR ...), so a jack client of norns links those ports to
 * crone:input_1/2, next to the sound card's, and keeps doing so as apps come and go. the
 * apps still play directly (lua sends the input monitor to TAPE only: _norns.monitor_out).
 *
 * left out: the sound card and its monitors (physical ports, <sink>:monitor_*), and norns'
 * own clients, which would feed back (crone, softcut, SuperCollider, the plugin bridge).
 * one app at a time (macOS's Devices > Audio Input) is not offered: app_audio_list is empty.
 */

#include <ctype.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#include <jack/jack.h>

#include <set>
#include <string>
#include <utility>
#include <vector>

#include "platform/linux/app_audio.h"

namespace {

const char *const OWN_CLIENTS[] = {"crone", "softcut", "SuperCollider", "zyxdrasil-plugin", "zyxdrasil-system-input"};
const char *const INPUTS[2] = {"crone:input_1", "crone:input_2"};

pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
pthread_cond_t wake = PTHREAD_COND_INITIALIZER;
jack_client_t *client = nullptr;
pthread_t worker;
bool running = false;                                // the worker keeps the links
bool changed = false;                                // a port came or went
bool gone = false;                                   // jack went away
std::set<std::pair<std::string, std::string>> links; // made by us, for taking them back

bool own_client(const std::string &name) {
    for (const char *c : OWN_CLIENTS) {
        if (name == c) {
            return true;
        }
    }
    return false;
}

bool has_word(const std::string &s, const char *w) {
    return s.find(w) != std::string::npos;
}

// which of norns' two inputs a port goes to: 1 left, 2 right, 3 both (mono); 0: by order
int channel_of(const std::string &port) {
    std::string p = port;
    // PipeWire numbers a client's second stream: output_FL-3738
    size_t dash = p.rfind('-');
    if (dash != std::string::npos && dash + 1 < p.size() && isdigit((unsigned char)p[dash + 1])) {
        p = p.substr(0, dash);
    }
    if (has_word(p, "MONO") || has_word(p, "mono")) {
        return 3;
    }
    if (has_word(p, "FL") || has_word(p, "left") || has_word(p, "Left")) {
        return 1;
    }
    if (has_word(p, "FR") || has_word(p, "right") || has_word(p, "Right")) {
        return 2;
    }
    return 0;
}

// the links there should be now: every app's outputs to crone's inputs
std::set<std::pair<std::string, std::string>> wanted(void) {
    std::set<std::pair<std::string, std::string>> want;
    const char **ports = jack_get_ports(client, nullptr, JACK_DEFAULT_AUDIO_TYPE, JackPortIsOutput);
    if (ports == nullptr) {
        return want;
    }
    std::string last_client;
    int order = 0;
    for (int i = 0; ports[i] != nullptr; i++) {
        std::string name = ports[i];
        size_t colon = name.find(':');
        if (colon == std::string::npos) {
            continue;
        }
        std::string owner = name.substr(0, colon), port = name.substr(colon + 1);
        jack_port_t *p = jack_port_by_name(client, ports[i]);
        if (p == nullptr || (jack_port_flags(p) & JackPortIsPhysical) || own_client(owner) ||
            port.compare(0, 8, "monitor_") == 0 || port.compare(0, 8, "capture_") == 0) {
            continue;
        }
        order = owner == last_client ? order + 1 : 0;
        last_client = owner;
        int ch = channel_of(port);
        if (ch == 0) {
            ch = order == 0 ? 1 : (order == 1 ? 2 : 0);
        }
        if (ch & 1) {
            want.insert({name, INPUTS[0]});
        }
        if (ch & 2) {
            want.insert({name, INPUTS[1]});
        }
    }
    jack_free(ports);
    return want;
}

void sync_links(void) {
    std::set<std::pair<std::string, std::string>> want = wanted();
    for (const auto &l : want) {
        if (links.count(l) != 0) {
            continue;
        }
        jack_port_t *p = jack_port_by_name(client, l.first.c_str());
        if (p != nullptr && jack_port_connected_to(p, l.second.c_str())) {
            continue; // someone linked it already: not ours to take back
        }
        int r = jack_connect(client, l.first.c_str(), l.second.c_str());
        if (r == 0) {
            links.insert(l);
            fprintf(stderr, "app_audio: %s -> %s\n", l.first.c_str(), l.second.c_str());
        }
    }
    // ports that went away took their links with them
    for (auto it = links.begin(); it != links.end();) {
        it = want.count(*it) == 0 ? links.erase(it) : std::next(it);
    }
}

void *keep_links(void *arg) {
    (void)arg;
    pthread_mutex_lock(&lock);
    while (running && !gone) {
        changed = false;
        pthread_mutex_unlock(&lock);
        sync_links();
        pthread_mutex_lock(&lock);
        if (running && !changed && !gone) {
            // a new app's ports: told by jack; every 2 s anyway
            struct timespec until;
            clock_gettime(CLOCK_REALTIME, &until);
            until.tv_sec += 2;
            pthread_cond_timedwait(&wake, &lock, &until);
        }
    }
    pthread_mutex_unlock(&lock);
    return nullptr;
}

// jack's thread: no jack calls here, the worker does them
void port_registered(jack_port_id_t id, int registered, void *arg) {
    (void)id;
    (void)registered;
    (void)arg;
    pthread_mutex_lock(&lock);
    changed = true;
    pthread_cond_signal(&wake);
    pthread_mutex_unlock(&lock);
}

void jack_gone(void *arg) {
    (void)arg;
    pthread_mutex_lock(&lock);
    gone = true;
    pthread_cond_signal(&wake);
    pthread_mutex_unlock(&lock);
}

void stop(void) {
    if (client == nullptr) {
        return;
    }
    pthread_mutex_lock(&lock);
    running = false;
    pthread_cond_signal(&wake);
    pthread_mutex_unlock(&lock);
    pthread_join(worker, nullptr);
    if (!gone) {
        for (const auto &l : links) {
            jack_disconnect(client, l.first.c_str(), l.second.c_str());
        }
    }
    links.clear();
    jack_client_close(client);
    client = nullptr;
    gone = false;
    fprintf(stderr, "app_audio: stopped\n");
}

bool start(void) {
    jack_status_t status;
    client = jack_client_open("zyxdrasil-system-input", JackNoStartServer, &status);
    if (client == nullptr) {
        fprintf(stderr, "app_audio: no jack (status 0x%x)\n", (unsigned)status);
        return false;
    }
    jack_set_port_registration_callback(client, port_registered, nullptr);
    jack_on_shutdown(client, jack_gone, nullptr);
    if (jack_activate(client) != 0) {
        jack_client_close(client);
        client = nullptr;
        return false;
    }
    gone = false;
    running = true;
    if (pthread_create(&worker, nullptr, keep_links, nullptr) != 0) {
        running = false;
        jack_client_close(client);
        client = nullptr;
        return false;
    }
    fprintf(stderr, "app_audio: every app's sound goes to norns' input\n");
    return true;
}

} // namespace

extern "C" {

int app_audio_available(void) {
    return 1;
}

int app_audio_list(app_audio_app_t *out, int max) {
    (void)out;
    (void)max;
    return 0;
}

int app_audio_select(const char *bundle) {
    stop();
    if (bundle == nullptr) {
        return 1;
    }
    if (strcmp(bundle, APP_AUDIO_SYSTEM) != 0) {
        fprintf(stderr, "app_audio: one app at a time is not offered on linux (%s)\n", bundle);
        return 0;
    }
    return start() ? 1 : 0;
}

const char *app_audio_current(void) {
    if (client == nullptr) {
        return nullptr;
    }
    pthread_mutex_lock(&lock);
    bool dead = gone;
    pthread_mutex_unlock(&lock);
    return dead ? nullptr : APP_AUDIO_SYSTEM;
}

} // extern "C"
