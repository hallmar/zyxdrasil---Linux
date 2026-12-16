/*
 * rack_link.cc: norns' side of the plugin host (src/rack/plugin_rack.c).
 *
 * a thread keeps a connection to <home>/.plugin-rack.sock (src/rack/rack_proto.h; home is
 * HOME here, linux/zyxdrasil.sh sets it), and connects again when the host comes back. what
 * the host says goes to lua, _norns.plugin_status(loaded, name, gui, has_gui, error) and
 * _norns.plugin_list() (lua/core/zyxdrasil_audio.lua, lua/core/menu/plugin.lua), and a
 * message to the window when the plugin changes. lua sends with _norns.plugin_cmd(msg).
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

#include <lauxlib.h>
#include <lua.h>

#include "call.h"
#include "rack_link.h"
#include "rack_proto.h"
#include "window.h"

namespace {

std::mutex lock;
int sock = -1; // under lock
std::thread worker;
std::string last_name, last_error;
const char *const HOST_STOPPED = "plugin host stopped";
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
    if (!note.empty()) {
        window_message(note.c_str(), 0);
    }
    const char *args[] = {loaded.c_str(), name.c_str(), gui.c_str(), has_gui.c_str(), error.c_str()};
    norns_call("plugin_status", 5, args);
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
            // the host went away (norns keeps running): no plugin until it is back, and it
            // says so (a plugin crashed it; linux/zyxdrasil.sh starts it again, three quick
            // stops in a row and it doesn't). when it is back, its status says what happened
            {
                std::lock_guard<std::mutex> g(lock);
                close(sock);
                sock = -1;
            }
            last_loaded = false;
            last_name.clear();
            if (last_error != HOST_STOPPED) {
                last_error = HOST_STOPPED;
                window_message(HOST_STOPPED, 0);
            }
            const char *args[] = {"0", "", "0", "0", HOST_STOPPED};
            norns_call("plugin_status", 5, args);
            continue;
        }
        msg[n] = '\0';
        std::vector<std::string> f = fields(msg);
        if (f[0] == "status") {
            status(f);
        } else if (f[0] == "list") {
            norns_call("plugin_list", 0, NULL);
        }
    }
}

// _norns.plugin_cmd(msg): true when the host has it
int lua_plugin_cmd(lua_State *l) {
    lua_pushboolean(l, rack_link_send(luaL_checkstring(l, 1)));
    return 1;
}

} // namespace

void rack_link_start(void) {
    static bool started = false;
    if (started) {
        return;
    }
    started = true;
    worker = std::thread(run);
    worker.detach();
}

void rack_link_register(lua_State *l) {
    lua_pushcfunction(l, lua_plugin_cmd);
    lua_setfield(l, -2, "plugin_cmd");
}

bool rack_link_send(const char *msg) {
    std::lock_guard<std::mutex> g(lock);
    if (sock < 0) {
        return false;
    }
    return send(sock, msg, strlen(msg), MSG_NOSIGNAL) >= 0;
}
