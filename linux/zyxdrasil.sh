#!/bin/bash
# linux/zyxdrasil.sh: starts Zyxdrasil, built on upstream norns (linux/build.sh).
#
#   linux/zyxdrasil.sh [--terminal]
#     --terminal: norns' Lua prompt and log in this terminal (otherwise ~/zyxdrasil/norns.log)
#
# What runs: norns (matron, which runs Zyxdrasil's Lua, and crone, norns' audio mixer and
# softcut) and SuperCollider (sclang, which starts scsynth, Zyxdrasil's engine). Their
# sound goes through PipeWire, as any other program's on the desktop. Closing the window,
# SLEEP or ctrl-c stops all of it; RESTART starts norns and SuperCollider again.
#
# Zyxdrasil's home is ~/zyxdrasil (or $ZYXDRASIL_HOME). norns and SuperCollider run with
# it as their HOME, laid out as a norns' /home/we:
#   norns                a link to the built norns (build/norns-src: Lua, SuperCollider
#                        classes, fonts)
#   dust/code/zyxdrasil  a link to the Zyxdrasil this app comes with (build/zyxdrasil)
#   dust/audio, dust/data  your samples, projects and settings
#   matronrc.lua         norns' devices: the window (written at every start)
#   audio.conf           the buffer (SYSTEM > AUDIO), read at every start
#   rack/                the plugin host's files: the plugins found, the one in use, their state
#   norns.log, sclang.log, plugin_rack.log, daw_bridge.log  the logs; the run before's
#                        as <name>.1
# Zyxdrasil names /home/we in places: src/home_we maps it to this home.

set -u

IN_TERMINAL=0
case "${1:-}" in
    --terminal) IN_TERMINAL=1 ;;
    "") ;;
    *)
        echo "usage: $0 [--terminal]" >&2
        exit 2
        ;;
esac

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$REPO/build"
NORNS_BIN="$BUILD/waf/norns"
HOME_WE_LIB="$BUILD/waf/libzyxdrasil-home-we.so"
NORNS_TREE="$BUILD/norns-src"
SCRIPT="$BUILD/zyxdrasil"
RACK_BIN="$BUILD/waf/plugin_rack"
BRIDGE_BIN="$BUILD/waf/daw_bridge"

say() { echo "zyxdrasil: $*"; }
fail() {
    say "$*" >&2
    exit 1
}

for f in "$NORNS_BIN" "$HOME_WE_LIB" "$NORNS_TREE/lua/core/norns.lua" "$SCRIPT/zyxdrasil.lua"; do
    [ -e "$f" ] || fail "not built ($f is missing): run linux/build.sh"
done
command -v sclang >/dev/null || fail "no SuperCollider: sudo apt install supercollider-language supercollider-server"

ZHOME="${ZYXDRASIL_HOME:-$HOME/zyxdrasil}"
mkdir -p "$ZHOME" || fail "can't make $ZHOME"
ZHOME="$(cd "$ZHOME" && pwd -P)"

# one Zyxdrasil at a time (an older build's too: its norns is also called "norns"). only
# this script holds the lock: the programs it starts get it closed (9>&-), so one left
# behind can't keep the next start out (stop_strays stops it)
exec 9>"$ZHOME/.lock"
if ! flock -n 9 || pgrep -u "$(id -u)" -x norns >/dev/null; then
    fail "Zyxdrasil is running already"
fi

#### the home

# a link pointing at `target`, unless something that isn't a link is in the way
link() {
    local target="$1" name="$2"
    if [ -L "$name" ]; then
        [ "$(readlink "$name")" = "$target" ] || ln -sfn "$target" "$name"
    elif [ -e "$name" ]; then
        fail "$name is in the way (not a link): move it elsewhere"
    else
        ln -s "$target" "$name"
    fi
}

cd "$ZHOME"
mkdir -p dust/code dust/audio/tape dust/data
link "$NORNS_TREE" norns
link "$SCRIPT" dust/code/zyxdrasil
# the norns release this is: scripts can ask for it (norns.version)
cp "$NORNS_TREE/update/version.txt" version.txt

# norns' devices. input:sdl only where the norns has it
cat > "$ZHOME/matronrc.lua" <<'END'
-- Zyxdrasil's window (written by the launcher at every start): the screen and its
-- controls, and the computer's keyboard. src/window
_boot.add_io('screen:sdl', {})
pcall(_boot.add_io, 'input:sdl', {})
END

# SuperCollider's class folders: norns' and the scripts' (as norns-config.sc sets them up)
mkdir -p .config/SuperCollider .local/share/SuperCollider/Extensions
cat > .config/SuperCollider/sclang_conf.yaml <<EOF
includePaths:
    - "$ZHOME/norns/sc/core"
    - "$ZHOME/norns/sc/engines"
    - "$ZHOME/dust"
excludePaths:
    []
postInlineWarnings: false
EOF

#### sound: PipeWire, through its JACK library

# the buffer from SYSTEM > AUDIO (audio.conf), at every start: RESTART applies it. the rate
# is always 48 kHz, as on a norns: norns writes the tape and softcut's files as 48 kHz and
# counts softcut's seconds at that rate. a rate= line (from before) is left out
audio_settings() {
    AUDIO_RATE=48000
    AUDIO_PERIOD=256
    if [ -f audio.conf ]; then
        while IFS='=' read -r key value; do
            case "$key=$value" in
                period=64 | period=128 | period=256 | period=512 | period=1024) AUDIO_PERIOD="$value" ;;
            esac
        done < audio.conf
    fi
    export PIPEWIRE_QUANTUM="$AUDIO_PERIOD/$AUDIO_RATE"
}
audio_settings

PW_JACK=""
for d in "/usr/lib/$(uname -m)-linux-gnu/pipewire-0.3/jack" /usr/lib64/pipewire-0.3/jack /usr/lib/pipewire-0.3/jack; do
    if [ -e "$d/libjack.so.0" ]; then
        PW_JACK="$d"
        break
    fi
done
[ -n "$PW_JACK" ] || fail "no PipeWire JACK library: sudo apt install pipewire-jack"
export LD_LIBRARY_PATH="$PW_JACK${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# from the package (linux/make-release.sh), which brings two things Ubuntu has no package
# of: libmonome (in lib/, for USB grids and arcs) and audiowaveform (in bin/, last in PATH,
# so the system's own comes first). A checkout has them from linux/setup-deps.sh
[ -d "$REPO/lib" ] && export LD_LIBRARY_PATH="$REPO/lib:$LD_LIBRARY_PATH"
[ -d "$REPO/bin" ] && export PATH="$PATH:$REPO/bin"
# the desktop's default output and input as system:playback_N / system:capture_N, the
# names norns connects to
export PIPEWIRE_PROPS="{ jack.default-as-system = true }"
export JACK_NO_START_SERVER=1
jack_lsp >/dev/null 2>&1 || fail "PipeWire doesn't answer (is it running? systemctl --user status pipewire)"
say "sound through PipeWire, $AUDIO_RATE Hz, buffer $AUDIO_PERIOD"

#### what norns and SuperCollider run with

# the plugin host keeps the user's own home: plugins keep their settings and ROMs there
USER_HOME="$HOME"
export HOME="$ZHOME"
export ZYXDRASIL_HOME_WE="$ZHOME"
# sclang without a display of its own (no help browser or plot windows)
export QT_QPA_PLATFORM=offscreen
# the window's name for the desktop (the .desktop file's StartupWMClass)
export SDL_VIDEO_X11_WMCLASS=zyxdrasil SDL_VIDEO_WAYLAND_WMCLASS=zyxdrasil
# /home/we in the programs norns and SuperCollider start, not in the launcher's own
PRELOAD="$HOME_WE_LIB${LD_PRELOAD:+:$LD_PRELOAD}"

#### running

NORNS_JOB=""
SCLANG_PID=""
RACK_JOB=""
BRIDGE_JOB=""

new_log() {
    [ -f "$1" ] && mv -f "$1" "$1.1"
    : > "$1"
}

start_norns() {
    # the computer's input starts off unless it was left on (the window's input switch),
    # so a laptop's speakers can't howl into its microphone
    if [ -f .mic-on ]; then unset NORNS_INPUT_OFF; else export NORNS_INPUT_OFF=1; fi
    rm -f .zyxdrasil-restart
    if [ $IN_TERMINAL -eq 1 ]; then
        # a background job's input is /dev/null unless it is given another: this terminal
        LD_PRELOAD="$PRELOAD" "$NORNS_BIN" <&0 9>&- &
    else
        new_log norns.log
        LD_PRELOAD="$PRELOAD" "$NORNS_BIN" < /dev/null >> norns.log 2>&1 9>&- &
    fi
    NORNS_JOB=$!
}

# a helper next to norns, kept running: started again when it stops (a crash), unless it
# stops three times within seconds of starting. $1: its log, $2: what to call it, then the
# command. The job's id in $! as it returns
keep_running() {
    local log="$1" called="$2"
    shift 2
    new_log "$log"
    (
        trap 'kill -TERM "$child" 2>/dev/null; wait "$child"; exit 0' TERM
        quick=0
        while [ $quick -lt 3 ]; do
            began=$SECONDS
            "$@" < /dev/null >> "$log" 2>&1 &
            child=$!
            wait "$child"
            status=$?
            [ $status -eq 0 ] && exit 0
            if [ $((SECONDS - began)) -lt 10 ]; then quick=$((quick + 1)); else quick=0; fi
            echo "zyxdrasil: $called stopped ($status)" >> "$log"
            sleep 1
        done
        echo "zyxdrasil: $called stopped three times in a row; not started again" >> "$log"
    ) 9>&- &
}

# stops a job keep_running started (its id: $1), and what it runs
stop_kept() {
    [ -n "$1" ] || return 0
    kill -TERM "$1" 2>/dev/null
    local n=0
    while kill -0 "$1" 2>/dev/null && [ $n -lt 50 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    pkill -KILL -P "$1" 2>/dev/null
    kill -KILL "$1" 2>/dev/null
    wait "$1" 2>/dev/null
}

# the CLAP plugin host (SYSTEM > PLUGIN, the PLUG input), a program of its own: a plugin
# that crashes takes only it down (the host leaves that plugin out when it starts again)
start_rack() {
    [ -x "$RACK_BIN" ] || return 0
    keep_running plugin_rack.log "the plugin host" env HOME="$USER_HOME" NORNS_HOME="$ZHOME" "$RACK_BIN"
    RACK_JOB=$!
}

stop_rack() {
    stop_kept "$RACK_JOB"
    RACK_JOB=""
}

# the DAW plugin's other end (src/bridge): idle until a DAW plays the plugin, then the
# DAW's sound and MIDI into norns and norns' sound back. 127.0.0.1 only
start_bridge() {
    [ -x "$BRIDGE_BIN" ] || return 0
    keep_running daw_bridge.log "the DAW bridge" "$BRIDGE_BIN"
    BRIDGE_JOB=$!
}

stop_bridge() {
    stop_kept "$BRIDGE_JOB"
    BRIDGE_JOB=""
}

# crone's ports are there: norns' audio is up, SuperCollider can connect to it
crone_up() {
    jack_lsp 2>/dev/null | grep -qx 'crone:input_1'
}

start_sclang() {
    local n=0
    until crone_up; do
        n=$((n + 1))
        if [ $n -gt 100 ] || ! kill -0 "$NORNS_JOB" 2>/dev/null; then
            say "norns' audio did not start (norns.log), SuperCollider not started"
            return
        fi
        sleep 0.1
    done
    new_log sclang.log
    # a session of its own, so that stopping it stops scsynth too
    LD_PRELOAD="$PRELOAD" setsid sclang -D < /dev/null >> sclang.log 2>&1 9>&- &
    SCLANG_PID=$!
}

stop_sclang() {
    [ -n "$SCLANG_PID" ] || return 0
    kill -TERM -- "-$SCLANG_PID" 2>/dev/null
    local n=0
    while kill -0 -- "-$SCLANG_PID" 2>/dev/null && [ $n -lt 30 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    kill -KILL -- "-$SCLANG_PID" 2>/dev/null
    SCLANG_PID=""
}

stop_norns() {
    [ -n "$NORNS_JOB" ] || return 0
    kill -TERM "$NORNS_JOB" 2>/dev/null
    local n=0
    while kill -0 "$NORNS_JOB" 2>/dev/null && [ $n -lt 30 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    kill -KILL "$NORNS_JOB" 2>/dev/null
    wait "$NORNS_JOB" 2>/dev/null
    NORNS_JOB=""
}

# Zyxdrasil's own programs (aubiogo, oscconnect, osccpu), started in the
# background by the script: they live in its folder, and nothing else does
stop_helpers() {
    local dir p exe
    dir="$(cd "$SCRIPT" 2>/dev/null && pwd -P)"
    # no folder, nothing to stop (an empty one would match every program)
    [ -n "$dir" ] && [ "$dir" != / ] || return 0
    for p in /proc/[0-9]*; do
        exe="$(readlink "$p/exe" 2>/dev/null)" || continue
        case "$exe" in "$dir"/*) kill -TERM "${p#/proc/}" 2>/dev/null ;; esac
    done
}

# what an earlier run in this home left when it was stopped without its cleanup (kill -9,
# a terminal closed by force): its helper loops (this script, in this home), the plugin
# host and the DAW bridge (this build's), SuperCollider (in this home) and Zyxdrasil's
# programs. they hold the DAW's port and SuperCollider's. called with the lock held, so
# that run is gone
stop_strays() {
    local p pid exe cwd ppid pids="" names=""
    for p in /proc/[0-9]*; do
        pid="${p#/proc/}"
        [ "$pid" != $$ ] || continue
        exe="$(readlink "$p/exe" 2>/dev/null)" || continue
        cwd="$(readlink "$p/cwd" 2>/dev/null)" || continue
        ppid="$(sed -n 's/^PPid:[[:space:]]*//p' "$p/status" 2>/dev/null)"
        [ "$ppid" != $$ ] || continue # this script's own
        case "$exe" in
            "$RACK_BIN" | "$BRIDGE_BIN") ;;
            */sclang | */scsynth) [ "$cwd" = "$ZHOME" ] || continue ;;
            */bash)
                [ "$cwd" = "$ZHOME" ] || continue
                tr '\0' ' ' < "$p/cmdline" 2>/dev/null | grep -q "linux/zyxdrasil.sh" || continue
                ;;
            *) continue ;;
        esac
        kill -TERM "$pid" 2>/dev/null || continue
        pids="$pids $pid"
        names="$names ${exe##*/}"
    done
    stop_helpers
    [ -n "$pids" ] || return 0
    say "stopped what an earlier run left:$names"
    local n=0
    while [ $n -lt 30 ]; do
        local alive=0
        for pid in $pids; do kill -0 "$pid" 2>/dev/null && alive=1; done
        [ $alive -eq 1 ] || return 0
        sleep 0.1
        n=$((n + 1))
    done
    for pid in $pids; do kill -KILL "$pid" 2>/dev/null; done
}

stop_all() {
    trap '' INT TERM
    stop_helpers
    stop_sclang
    stop_norns
    stop_rack
    stop_bridge
}
trap stop_all EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

stop_strays
start_rack
start_bridge
start_norns
start_sclang
[ $IN_TERMINAL -eq 1 ] || say "running (log: $ZHOME/norns.log). Close the window to stop."

while :; do
    wait "$NORNS_JOB"
    [ -f .zyxdrasil-restart ] || break
    say "restarting"
    stop_helpers
    stop_sclang
    stop_rack
    stop_bridge
    NORNS_JOB=""
    # crone's ports go with norns
    n=0
    while crone_up && [ $n -lt 30 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    audio_settings
    say "sound through PipeWire, $AUDIO_RATE Hz, buffer $AUDIO_PERIOD"
    start_rack
    start_bridge
    start_norns
    start_sclang
done
NORNS_JOB=""
