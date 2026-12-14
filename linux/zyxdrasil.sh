#!/bin/bash
# Zyxdrasil on a linux computer: its norns engine (matron, crone, sclang) and the plugin
# bridge, with HOME set to Zyxdrasil's home. see BUILDING.md.
#
# layout of the home (inside it the same as /home/we on a norns, which the engine expects):
#   <home>/norns          this framework's tree (a link to it, made on first start)
#   <home>/dust           audio, data, and code/zyxdrasil: a link to the Zyxdrasil script this
#                         framework ships (read-only in the package, see linux/build-zyxdrasil.sh)
#   <home>/matronrc.lua   written on first start (the window)
#   <home>/.config/SuperCollider/sclang_conf.yaml   written on first start
#   <home>/norns.log, sclang.log   the logs (the previous run's: norns.log.1, sclang.log.1)
#
# the home is $NORNS_HOME, ~/zyxdrasil if not set.
#
# audio: with PipeWire running (Linux Mint, Ubuntu, Fedora ...) every jack client of norns
# (crone, scsynth, the plugin bridge, jack_connect) joins PipeWire's graph through its jack
# library: the sound card stays shared with the desktop and the DAW. the default output and
# input are named system:playback_N / system:capture_N, as norns expects
# (jack.default-as-system). without PipeWire, or with NORNS_JACKD=1, norns starts jackd on
# ALSA itself (the card is then norns' alone; device in NORNS_JACK_DEVICE, default hw:0).
#
# usage: linux/zyxdrasil.sh [--terminal]
#   default: matron logs to norns.log, sclang to sclang.log (no REPL)
#   --terminal: matron's lua REPL and log are this terminal
# what listens on the network, and why: SECURITY.md.

set -u

TERMINAL=0
[ "${1:-}" = "--terminal" ] && TERMINAL=1

REPO="$(cd "$(dirname "$0")/.." && pwd)"
NORNS_HOME="${NORNS_HOME:-$HOME/zyxdrasil}"
mkdir -p "$NORNS_HOME"
NORNS_HOME="$(cd "$NORNS_HOME" && pwd)"

# installed from the package (linux/make-release.sh): the tree is /opt/zyxdrasil/norns, with
# the Zyxdrasil script in /opt/zyxdrasil/zyxdrasil, libmonome in /opt/zyxdrasil/lib and
# audiowaveform (Zyxdrasil draws waveforms with it; Ubuntu has no package of it) in
# /opt/zyxdrasil/bin: last in PATH, so an audiowaveform of the system's own comes first
PACKAGED=0
if [ -f "$REPO/linux/packaged" ]; then
    PACKAGED=1
    PKG_ROOT="$(dirname "$REPO")"
    export LD_LIBRARY_PATH="$PKG_ROOT/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export PATH="${PATH:+$PATH:}$PKG_ROOT/bin"
    SCRIPT="$PKG_ROOT/zyxdrasil"
else
    SCRIPT="$REPO/build/zyxdrasil"
fi

# the lua core and sclang find norns at $HOME/norns: a link to this tree. a link to another
# one (the package and a checkout share the norns home) is moved to this one; a real folder
# there is left alone
if [ ! -e "$NORNS_HOME/norns" ] && [ ! -L "$NORNS_HOME/norns" ]; then
    ln -s "$REPO" "$NORNS_HOME/norns"
elif [ "$(cd "$NORNS_HOME/norns" 2>/dev/null && pwd -P)" != "$(cd "$REPO" && pwd -P)" ]; then
    if [ -L "$NORNS_HOME/norns" ]; then
        echo "zyxdrasil: $NORNS_HOME/norns now links to $REPO (was $(readlink "$NORNS_HOME/norns"))"
        ln -sfn "$REPO" "$NORNS_HOME/norns"
    else
        echo "zyxdrasil: $NORNS_HOME/norns is a folder, not a link to this tree ($REPO)."
        echo "           set NORNS_HOME to another folder, or move that one away."
        exit 1
    fi
fi

NORNS_BIN="$REPO/build/norns/norns"
if [ ! -x "$NORNS_BIN" ]; then
    echo "zyxdrasil: no norns binary, run linux/build.sh first"
    exit 1
fi
if [ ! -f "$SCRIPT/zyxdrasil.lua" ]; then
    echo "zyxdrasil: no Zyxdrasil script in $SCRIPT, run linux/build.sh first"
    exit 1
fi

# the plugin host runs with the user's own home: plugins keep their settings (and ROMs) there
USER_HOME="$HOME"
export HOME="$NORNS_HOME"
# we start (or join) the jack server ourselves; clients must not autostart a second one
export JACK_NO_START_SERVER=1
# no norns hardware: the keyboard drives K1-3 / E1-3 when nothing else wants the keys
# (lua/core/keyboard.lua)
export NORNS_HARDWARE_KEYS=1
# the lua core hides device-only menus (wifi, update)
export NORNS_PLATFORM=linux
# the device window: its icon
if [ -f "$REPO/linux/zyxdrasil-icon.png" ]; then
    export NORNS_ICON="$REPO/linux/zyxdrasil-icon.png"
elif [ -f /usr/share/icons/hicolor/256x256/apps/zyxdrasil.png ]; then
    export NORNS_ICON=/usr/share/icons/hicolor/256x256/apps/zyxdrasil.png
fi
# sclang without a display of its own (no help browser, no plot windows)
export QT_QPA_PLATFORM=offscreen
cd "$NORNS_HOME"

mkdir -p dust/code dust/audio dust/data

# the script: dust/code/zyxdrasil is a link to the one this framework ships (the package's,
# or this checkout's build). a folder there (a clone from before) is moved out of dust, so
# that SuperCollider doesn't compile its engine twice; nothing in it is deleted
LINK="dust/code/zyxdrasil"
if [ -L "$LINK" ]; then
    [ "$(readlink "$LINK")" = "$SCRIPT" ] || ln -sfn "$SCRIPT" "$LINK"
else
    if [ -e "$LINK" ]; then
        old="$NORNS_HOME/zyxdrasil-old-$(date +%Y%m%d-%H%M%S)"
        mv "$LINK" "$old"
        echo "zyxdrasil: $NORNS_HOME/$LINK was a folder: moved to $old (Zyxdrasil comes with the app now)"
    fi
    ln -s "$SCRIPT" "$LINK"
fi
# the norns release this is (update/version.txt): scripts check it (norns.version.update)
if [ -f "$REPO/update/version.txt" ] && ! cmp -s "$REPO/update/version.txt" version.txt; then
    cp "$REPO/update/version.txt" version.txt
fi
if [ ! -f matronrc.lua ]; then
    cat > matronrc.lua <<'EOF'
-- linux: the Zyxdrasil window (screen:sdl), with the screen, keys and encoders, and
-- the buttons for GRID, ARC, KEYS, CROW and MIC (F10: the screen only, F11: full screen).
-- keys/encoders: Alt + 1 2 3 and QW AS ZX on the keyboard (see the README), or the mouse on
-- the device.
_boot.add_io('screen:sdl', {scale = 8})
EOF
fi

SC_CONF="$NORNS_HOME/.config/SuperCollider"
mkdir -p "$SC_CONF" "$NORNS_HOME/.local/share/SuperCollider/Extensions"
if [ ! -f "$SC_CONF/sclang_conf.yaml" ]; then
    # the include paths norns-config.sc sets up on the device
    cat > "$SC_CONF/sclang_conf.yaml" <<EOF
includePaths:
    - "$NORNS_HOME/norns/sc/core"
    - "$NORNS_HOME/norns/sc/engines"
    - "$NORNS_HOME/dust"
excludePaths:
    []
postInlineWarnings: false
EOF
fi

# one norns at a time: a second one finds the OSC ports taken
if pgrep -x norns >/dev/null; then
    echo "zyxdrasil: Zyxdrasil is already running (close its window first)"
    exit 1
fi

# processes we started
PIDS=""

# a process and everything below it (sclang -> scsynth), children first.
# by parent pid, so a SuperCollider of your own is never touched
tree() {
    local c
    for c in $(pgrep -P "$1" 2>/dev/null); do tree "$c"; done
    echo "$1"
}

kill_tree() {
    local all p n=0
    all="$(tree "$1")"
    for p in $all; do kill "$p" 2>/dev/null; done
    while :; do
        local alive=""
        for p in $all; do kill -0 "$p" 2>/dev/null && alive="$alive $p"; done
        [ -z "$alive" ] && return
        n=$((n + 1))
        if [ $n -gt 25 ]; then
            for p in $alive; do kill -9 "$p" 2>/dev/null; done
            return
        fi
        sleep 0.2
    done
}

# the helper programs Zyxdrasil starts (its lib/*/run.sh: nohup, so they are outside the
# process trees above and outlive norns when it does not quit cleanly): every process whose
# program lives in the script's folder. only programs from that folder are touched
stop_script_helpers() {
    local dir d exe
    dir="$(cd "$NORNS_HOME/dust/code/zyxdrasil" 2>/dev/null && pwd -P)" || return 0
    for d in /proc/[0-9]*; do
        exe="$(readlink "$d/exe" 2>/dev/null)" || continue
        case "$exe" in "$dir"/*) kill "${d#/proc/}" 2>/dev/null ;; esac
    done
}

cleanup() {
    # once cleaning up, a second ctrl-c or kill does not cut it short (it would leave
    # processes running)
    trap '' INT TERM
    # Zyxdrasil's helpers first: instant, and they are outside the trees below
    stop_script_helpers
    # reverse start order: jackd goes last, after everything that plays through it
    local p rev=""
    for p in $PIDS; do rev="$p $rev"; done
    for p in $rev; do kill_tree "$p"; done
    wait 2>/dev/null
}
# ctrl-c / kill: exit (and so clean up), also when it comes in the middle of a restart
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# rate and buffer: SYSTEM > AUDIO (lua/core/menu/audio.lua) writes audio.conf (rate=
# period=; the devices are PipeWire's default output and input, chosen in the desktop's
# sound settings) and restarts through AUDIO_MARK. NORNS_JACK_RATE / NORNS_JACK_PERIOD in
# the environment win.
AUDIO_CONF="$NORNS_HOME/audio.conf"
read_audio_conf() {
    JACK_RATE=48000
    JACK_PERIOD=256
    if [ -f "$AUDIO_CONF" ]; then
        local k v
        while IFS='=' read -r k v; do
            case "$k" in
            rate) case "$v" in 44100 | 48000 | 88200 | 96000) JACK_RATE="$v" ;; esac ;;
            period) case "$v" in 64 | 128 | 256 | 512 | 1024) JACK_PERIOD="$v" ;; esac ;;
            esac
        done < "$AUDIO_CONF"
    fi
    JACK_RATE="${NORNS_JACK_RATE:-$JACK_RATE}"
    JACK_PERIOD="${NORNS_JACK_PERIOD:-$JACK_PERIOD}"
}

# PipeWire's jack library (what pw-jack does), when PipeWire runs
PW_JACK_LIB=""
if [ "${NORNS_JACKD:-0}" != 1 ] && pgrep -x pipewire >/dev/null 2>&1; then
    for d in "${NORNS_PW_JACK_LIB:-}" /usr/lib/"$(uname -m)"-linux-gnu/pipewire-0.3/jack \
        /usr/lib64/pipewire-0.3/jack /usr/lib/pipewire-0.3/jack; do
        if [ -n "$d" ] && [ -e "$d/libjack.so.0" ]; then
            PW_JACK_LIB="$d"
            break
        fi
    done
    if [ -z "$PW_JACK_LIB" ]; then
        echo "zyxdrasil: PipeWire runs, but its jack library is missing: sudo apt install pipewire-jack"
        echo "          (or NORNS_JACKD=1 to give the sound card to a jackd of norns' own)"
        exit 1
    fi
fi

jack_up() {
    jack_lsp >/dev/null 2>&1
}

JACK_PID=""
start_audio() {
    read_audio_conf
    if [ -n "$PW_JACK_LIB" ]; then
        export LD_LIBRARY_PATH="$PW_JACK_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        # the default sink / source as system:playback_N / system:capture_N
        export PIPEWIRE_PROPS="{ jack.default-as-system = true }"
        # norns' buffer and rate while it runs (the graph follows the smallest request)
        export PIPEWIRE_QUANTUM="$JACK_PERIOD/$JACK_RATE"
        echo "zyxdrasil: audio through PipeWire (${JACK_RATE} Hz, period ${JACK_PERIOD})"
        jack_up && return 0
        echo "zyxdrasil: PipeWire's jack server does not answer"
        return 1
    fi
    if jack_up; then
        echo "zyxdrasil: using the jack server that runs"
        return 0
    fi
    local dev="${NORNS_JACK_DEVICE:-hw:0}"
    echo "zyxdrasil: starting jackd (alsa $dev, ${JACK_RATE} Hz, period ${JACK_PERIOD})"
    jackd -d alsa -d "$dev" -r "$JACK_RATE" -p "$JACK_PERIOD" -n 2 < /dev/null > "$NORNS_HOME/jackd.log" 2>&1 &
    JACK_PID=$!
    PIDS="$PIDS $JACK_PID"
    local n=0
    while [ $n -lt 50 ]; do
        jack_up && return 0
        kill -0 "$JACK_PID" 2>/dev/null || break
        sleep 0.2
        n=$((n + 1))
    done
    echo "zyxdrasil: jackd did not start, see $NORNS_HOME/jackd.log"
    return 1
}
start_audio || exit 1

# SYSTEM > RESTART (matron/src/system_cmd.cc) leaves this and quits norns
RESTART_MARK="$NORNS_HOME/.norns-restart"
rm -f "$RESTART_MARK"

# a log, and the previous run's as <log>.1
new_log() {
    [ -f "$1" ] && mv -f "$1" "$1.1"
    : > "$1"
}

start_norns() {
    # the input starts off (a laptop's speakers would feed back into its microphone) unless
    # MIC was chosen: ~/.mic-on, written by the window's MIC button (lua/core/menu.lua)
    if [ -f "$NORNS_HOME/.mic-on" ]; then
        unset NORNS_INPUT_OFF
    else
        export NORNS_INPUT_OFF=1
    fi
    if [ $TERMINAL -eq 1 ]; then
        # explicit <&0: a non-interactive shell gives background jobs /dev/null as stdin
        "$NORNS_BIN" <&0 &
    else
        # no REPL: matron's input ends at once (matron/src/input.cc)
        new_log "$NORNS_HOME/norns.log"
        "$NORNS_BIN" < /dev/null >> "$NORNS_HOME/norns.log" 2>&1 &
    fi
    NORNS_PID=$!
    PIDS="$PIDS $NORNS_PID"
    # sclang wires scsynth into crone's jack ports, so wait for crone
    local n=0
    until jack_lsp 2>/dev/null | grep -q '^crone:input_5$'; do
        n=$((n + 1))
        if [ $n -gt 50 ] || ! kill -0 "$NORNS_PID" 2>/dev/null; then
            echo "zyxdrasil: crone did not come up, sclang not started (see $NORNS_HOME/norns.log)"
            return
        fi
        sleep 0.2
    done
    # -D: no REPL (without it sclang quits when its input ends)
    new_log "$NORNS_HOME/sclang.log"
    sclang -D < /dev/null >> "$NORNS_HOME/sclang.log" 2>&1 &
    SCLANG_PID=$!
    PIDS="$PIDS $SCLANG_PID"
}

# the new sclang must get the old one's OSC port (57120): stop the whole old tree first
stop_sclang() {
    [ -n "${SCLANG_PID:-}" ] && kill_tree "$SCLANG_PID"
}

# the CLAP plugin host (SYSTEM > PLUGIN, the PLUG input): one plugin, its sound into crone's
# input. a plugin that crashes takes only this down, not norns. it runs with the user's own
# home (plugins look for their settings there, and in ~/.clap), and keeps its own files in
# the Zyxdrasil home (NORNS_HOME/rack). started before norns, which connects to it. when a
# plugin takes it down it starts again, without that plugin (plugin_rack.c: "running"); it
# stops for good after three quick failures in a row (no jack, ...)
RACK_PID=""
start_rack() {
    if [ -x "$REPO/build/linux/plugin_rack" ]; then
        new_log "$NORNS_HOME/plugin_rack.log"
        (
            quick=0
            while :; do
                started=$SECONDS
                HOME="$USER_HOME" NORNS_HOME="$NORNS_HOME" "$REPO/build/linux/plugin_rack" \
                    < /dev/null >> "$NORNS_HOME/plugin_rack.log" 2>&1
                status=$?
                # 0: stopped by us (SIGTERM)
                [ $status -eq 0 ] && break
                if [ $((SECONDS - started)) -lt 10 ]; then quick=$((quick + 1)); else quick=0; fi
                if [ $quick -ge 3 ]; then
                    echo "zyxdrasil: the plugin host stopped ($status) three times, not started again" \
                        >> "$NORNS_HOME/plugin_rack.log"
                    break
                fi
                echo "zyxdrasil: the plugin host stopped ($status), starting it again" >> "$NORNS_HOME/plugin_rack.log"
                sleep 1
            done
        ) &
        RACK_PID=$!
        PIDS="$PIDS $RACK_PID"
    fi
}
start_rack

start_norns

# the norns side of the plugin (VST3 / CLAP / LV2): idle until the plugin plays in a DAW
BRIDGE_PID=""
start_bridge() {
    if [ -x "$REPO/build/linux/plugin_bridge" ]; then
        "$REPO/build/linux/plugin_bridge" < /dev/null > "$NORNS_HOME/plugin_bridge.log" 2>&1 &
        BRIDGE_PID=$!
        PIDS="$PIDS $BRIDGE_PID"
    fi
}
start_bridge

[ $TERMINAL -eq 0 ] && echo "zyxdrasil: matron log in $NORNS_HOME/norns.log (close the Zyxdrasil window or ctrl-c to stop)"

AUDIO_MARK="$NORNS_HOME/.norns-restart-audio"
rm -f "$AUDIO_MARK"
while :; do
    wait "$NORNS_PID"
    [ -f "$RESTART_MARK" ] || break
    rm -f "$RESTART_MARK"
    echo "zyxdrasil: restarting norns and sclang"
    stop_sclang
    # the old crone must be gone from jack before the new one registers
    n=0
    while jack_lsp 2>/dev/null | grep -q '^crone:' && [ $n -lt 25 ]; do
        sleep 0.2
        n=$((n + 1))
    done
    # new audio settings (SYSTEM > AUDIO): PipeWire takes the new quantum with the new
    # clients; a jackd of our own is started again
    if [ -f "$AUDIO_MARK" ]; then
        rm -f "$AUDIO_MARK"
        echo "zyxdrasil: restarting audio"
        [ -n "$BRIDGE_PID" ] && kill_tree "$BRIDGE_PID"
        [ -n "$RACK_PID" ] && kill_tree "$RACK_PID"
        if [ -n "$JACK_PID" ]; then
            kill_tree "$JACK_PID"
            JACK_PID=""
        fi
        start_audio || break
        start_bridge
        start_rack
    fi
    start_norns
done
