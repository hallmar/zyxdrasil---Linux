/*
 * plugin_rack_ctl.cc: matron's side of the plugin host (linux/rack/plugin_rack.c).
 *
 * a thread keeps a connection to <home>/.plugin-rack.sock (linux/rack/rack_proto.h; home is
 * HOME here, linux/zyxdrasil.sh sets it), and connects again when the host comes back. what
 * the host says goes to lua, _norns.plugin_status(loaded, name, gui, has_gui, error) and
 * _norns.plugin_list() (lua/core/menu.lua, lua/core/menu/plugin.lua), and to the window: the
 * PLUGIN toggle, and a note when the plugin changes. lua sends with _norns.plugin_cmd.
 */

#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "../../../../linux/rack/rack_proto.h"
#include "platform/linux/plugin_rack_ctl.h"
#include "platform/linux/sdl_bridge.h"

namespace {

std::mutex lock;
int sock = -1; // under lock
std::thread worker;
std::string last_name, last_error;
bool last_loaded = false;

int connect_rack(void) {
    const char *home = getenv("HOME");
    struct sockaddr_un a;
    memset(&a, 0, sizeof a);
    a.sun_family = AF_UNIX;
    if (home == NULL ||
        snprintf(a.sun_path, sizeof a.sun_path, "%s/%s", home, RACK_SOCKET) >= (int)sizeof a.sun_path) {
        return -1;
    }
    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    if (fd < 0) {
        return -1;
    }
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

std::vector<std::string> fields(const char *msg) {
    std::vector<std::string> f;
    std::string cur;
    for (const char *p = msg; *p; p++) {
        if (*p == '\t') {
            f.push_back(cur);
            cur.clear();
        } else {
            cur += *p;
        }
    }
    f.push_back(cur);
    return f;
}

void status(const std::vector<std::string> &f) {
    // status <loaded> <name> <gui> <has gui> <error>
    std::string loaded = f.size() > 1 ? f[1] : "0", name = f.size() > 2 ? f[2] : "";
    std::string gui = f.size() > 3 ? f[3] : "0", has_gui = f.size() > 4 ? f[4] : "0";
    std::string error = f.size() > 5 ? f[5] : "";
    bool is_loaded = loaded == "1";
    std::string note;
    if (!error.empty() && error != last_error) {
        note = error;
    } else if (is_loaded && name != last_name) {
        note = "plugin: " + name;
    } else if (!is_loaded && last_loaded) {
        note = "plugin: none";
    }
    last_error = error;
    last_name = is_loaded ? name : "";
    last_loaded = is_loaded;
    sdl_bridge_plugin_state(is_loaded, gui == "1", note.empty() ? NULL : note.c_str());
    const char *args[] = {loaded.c_str(), name.c_str(), gui.c_str(), has_gui.c_str(), error.c_str()};
    sdl_bridge_lua_call("plugin_status", 5, args);
}

void run(void) {
    for (;;) {
        int fd;
        {
            std::lock_guard<std::mutex> g(lock);
            fd = sock;
        }
        if (fd < 0) {
            fd = connect_rack();
            if (fd < 0) {
                sleep(1);
                continue;
            }
            std::lock_guard<std::mutex> g(lock);
            sock = fd;
        }
        struct pollfd p = {fd, POLLIN, 0};
        if (poll(&p, 1, 1000) <= 0) {
            continue;
        }
        char msg[RACK_MSG_MAX];
        ssize_t n = recv(fd, msg, sizeof msg - 1, 0);
        if (n <= 0) {
            // the host went away (norns keeps running): no plugin until it is back
            std::lock_guard<std::mutex> g(lock);
            close(sock);
            sock = -1;
            if (last_loaded) {
                last_loaded = false;
                last_name.clear();
                sdl_bridge_plugin_state(0, 0, NULL);
                const char *args[] = {"0", "", "0", "0", ""};
                sdl_bridge_lua_call("plugin_status", 5, args);
            }
            continue;
        }
        msg[n] = '\0';
        std::vector<std::string> f = fields(msg);
        if (f[0] == "status") {
            status(f);
        } else if (f[0] == "list") {
            sdl_bridge_lua_call("plugin_list", 0, NULL);
        }
    }
}

} // namespace

void plugin_rack_ctl_start(void) {
    worker = std::thread(run);
    worker.detach();
}

bool plugin_rack_send(const char *msg) {
    std::lock_guard<std::mutex> g(lock);
    if (sock < 0) {
        return false;
    }
    return send(sock, msg, strlen(msg), MSG_NOSIGNAL) >= 0;
}
