#!/bin/bash
# Zyxdrasil's tests. run from anywhere, after linux/build.sh:
#   linux/tests/run.sh [--no-build] [--verdandi <verdandi checkout>]
# --no-build: only what needs no build (CI). with --verdandi (or VERDANDI set) the
# provenance check runs too.
# needs: a C compiler, pkg-config, libsdl2-dev, libcairo2-dev, fonts-dejavu-core, lua5.3,
# patch, git, golang-go; third-party/clap (git submodule update --init third-party/clap)

set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO"
VERDANDI="${VERDANDI:-}"
NO_BUILD=0
while [ $# -gt 0 ]; do
    case "$1" in
    --no-build) NO_BUILD=1 ;;
    --verdandi) VERDANDI="${2:?--verdandi needs a folder}"; shift ;;
    *) echo "usage: $0 [--no-build] [--verdandi <checkout>]" >&2; exit 2 ;;
    esac
    shift
done

OUT="$REPO/build"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fails=0
run() { # name, command...
    local name="$1"
    shift
    if "$@" >"$T/out" 2>&1; then
        echo "ok    $name"
    else
        echo "FAIL  $name"
        sed 's/^/      /' "$T/out"
        fails=$((fails + 1))
    fi
}

# norns stays as monome published it: every change is a patch in patches/norns
pristine() {
    local s
    s="$(git -C third-party/norns status --porcelain --ignore-submodules=none)"
    [ -z "$s" ] || { echo "third-party/norns has changes:"; echo "$s"; return 1; }
    [ "$(git -C third-party/norns describe --tags --exact-match 2>/dev/null)" = v3.0.2 ] ||
        { echo "third-party/norns is not at v3.0.2"; return 1; }
}
run "norns untouched, at v3.0.2" pristine

# each patch applies exactly (no fuzz, no offset guessing) on norns, in order
patches() {
    mkdir "$T/norns"
    cp -a third-party/norns/{matron,crone,lua,sc,norns} "$T/norns/"
    local p
    for p in patches/norns/*.patch; do
        patch -d "$T/norns" -p1 --forward --batch --fuzz=0 --quiet <"$p" ||
            { echo "does not apply exactly: $p"; return 1; }
    done
    find "$T/norns" \( -name '*.rej' -o -name '*.orig' \) | grep . && return 1
    # our own Lua next to norns', never in place of a norns file (as build.sh adds it)
    local f
    for f in $(find lua -type f -name '*.lua'); do
        [ ! -e "$T/norns/$f" ] || { echo "$f would replace norns' own"; return 1; }
        mkdir -p "$(dirname "$T/norns/$f")"
        cp "$f" "$T/norns/$f"
    done
}
run "patches apply exactly, our Lua beside norns'" patches

# each patch says why it is there
headers() {
    local p
    for p in patches/norns/*.patch; do
        grep -q "Zyxdrasil for Linux, patch to monome/norns v3.0.2" "$p" || { echo "no header: $p"; return 1; }
    done
}
run "patches have their header" headers

# WINDOW_PNG=<folder>: the window test draws the window there too, to look at
run "window: layout, looks, drawing" sh -c "cc -std=gnu11 -O2 -Wall -Wextra -Werror -I src/window \
    linux/tests/window_test.c src/window/layout.c src/window/look.c src/window/paint.c \
    \$(pkg-config --cflags --libs cairo) -lm -o '$T/window' && '$T/window' ${WINDOW_PNG:-}"

run "keymap" sh -c "cc -std=gnu11 -Wall -Wextra -Werror -I src/window \$(pkg-config --cflags sdl2) \
    linux/tests/keymap_test.c src/window/keymap.c -o '$T/keymap' && '$T/keymap'"

# the virtual grid and arc (a debug build's): their windows (WINDOW_PNG draws them too),
# and their side of monome's protocol over a pseudo terminal, with the test as the host
run "virtual grid: its window" sh -c "cc -std=gnu11 -O2 -Wall -Wextra -Werror -I src/window -I src/grid \
    linux/tests/grid_view_test.c src/window/grid_view.c src/window/look.c src/grid/mext.c \
    \$(pkg-config --cflags --libs cairo) -lm -o '$T/grid_view' && '$T/grid_view' ${WINDOW_PNG:-}"
run "virtual arc: its window" sh -c "cc -std=gnu11 -O2 -Wall -Wextra -Werror -I src/window -I src/grid \
    linux/tests/arc_view_test.c src/window/arc_view.c src/window/look.c src/grid/mext.c \
    \$(pkg-config --cflags --libs cairo) -lm -o '$T/arc_view' && '$T/arc_view' ${WINDOW_PNG:-}"
run "virtual grid and arc: the protocol" sh -c "cc -std=gnu11 -O2 -Wall -Wextra -Werror -I src/grid \
    linux/tests/vdevice_test.c src/grid/mext.c src/grid/vdevice.c -lpthread -o '$T/vdevice' && '$T/vdevice'"

# the INPUT switch: which ports each mode plugs into norns' input (and a DAW's, while one
# plays)
run "input switch: the ports" sh -c "cc -std=gnu11 -Wall -Wextra -Werror -I src/audio \
    linux/tests/route_test.c src/audio/route.c -o '$T/route' && '$T/route'"

# the DAW bridge's two clocks, on made-up ones (90 s of them, in a few seconds)
run "DAW bridge: the two clocks" sh -c "cc -std=gnu11 -O2 -Wall -Wextra -Werror -Wno-format-truncation \
    -I src/bridge linux/tests/clock_match_test.c src/bridge/clock_match.c \
    \$(pkg-config --cflags --libs samplerate) -lm -o '$T/clock_match' && '$T/clock_match'"

# the CLAP plugin host's core, with a test instrument; a copy of it named Zyxdrasil.clap
# stands for Zyxdrasil's own plugin, which a scan leaves out
host_test() {
    [ -f third-party/clap/include/clap/clap.h ] ||
        { echo "no third-party/clap: git submodule update --init third-party/clap"; return 1; }
    mkdir -p "$T/clap" &&
        cc -std=gnu11 -O2 -Wall -shared -fPIC -I third-party/clap/include linux/tests/rack_test_synth.c -lm \
            -o "$T/clap/test.clap" &&
        cp "$T/clap/test.clap" "$T/clap/Zyxdrasil.clap" &&
        cc -std=gnu11 -O2 -Wall -I src/rack -I third-party/clap/include linux/tests/rack_host_test.c \
            src/rack/rack_host.c -ldl -lm -lpthread -o "$T/rack_host" &&
        "$T/rack_host" "$T/clap"
}
run "plugin host: a test instrument" host_test

# the shipped script: linux/import-zyxdrasil.sh and the programs linux/build-zyxdrasil.sh makes
run "the shipped Zyxdrasil (import, oscnotify)" bash linux/tests/zyxdrasil_ship_test.sh

# on the copy the patches test made
run "only zyxdrasil" sh -c "cd '$T/norns' && lua5.3 '$REPO/linux/tests/only_zyxdrasil_test.lua'"
run "SYSTEM > LOOK" sh -c "cd '$T/norns' && lua5.3 '$REPO/linux/tests/look_menu_test.lua'"
run "audio controls: INPUT, PLUGIN, OUT, MUTE" sh -c "cd '$T/norns' && lua5.3 '$REPO/linux/tests/audio_controls_test.lua'"
run "SYSTEM > AUDIO" sh -c "cd '$T/norns' && lua5.3 '$REPO/linux/tests/audio_menu_test.lua'"
run "SYSTEM > PLUGIN" sh -c "cd '$T/norns' && lua5.3 '$REPO/linux/tests/plugin_menu_test.lua'"
run "virtual grid and arc: their slots" sh -c "cd '$T/norns' && lua5.3 '$REPO/linux/tests/virtual_slots_test.lua'"

# libmonome itself opens the virtual grid and arc, as norns does (libmonome comes with
# linux/setup-deps.sh, as norns' build needs it)
libmonome_test() {
    cc -std=gnu11 -O2 -Wall -Wextra -Werror -I src/grid -I /usr/local/include linux/tests/vdevice_libmonome_test.c \
        src/grid/mext.c src/grid/vdevice.c src/grid/serial_hook.c -L/usr/local/lib64 -L/usr/local/lib \
        -Wl,-rpath,/usr/local/lib64:/usr/local/lib -lmonome -ldl -lpthread -o "$T/vdevice_libmonome" &&
        timeout 30 "$T/vdevice_libmonome"
}

# the DAW plugin as a DAW loads it (its CLAP build), against a stand-in bridge
daw_plugin_test() {
    cc -std=gnu11 -O2 -Wall -Wextra -Werror -I src/bridge -I third-party/clap/include linux/tests/daw_plugin_test.c \
        -ldl -lm -lpthread -o "$T/daw_plugin" &&
        timeout 60 "$T/daw_plugin" "$OUT/daw-plugin/Zyxdrasil.clap"
}

if [ $NO_BUILD -eq 1 ]; then
    echo "skip  /home/we, libmonome, the DAW plugin, build paths (--no-build)"
elif [ -f "$OUT/waf/libzyxdrasil-home-we.so" ]; then
    run "/home/we" bash linux/tests/home_we_test.sh "$OUT/waf/libzyxdrasil-home-we.so"
    run "virtual grid and arc: libmonome opens them" libmonome_test
    run "the DAW plugin: in a DAW's place" daw_plugin_test
else
    echo "FAIL  /home/we: not built (linux/build.sh)"
    fails=$((fails + 1))
fi

# the programs carry no path of the computer they were built on, and no sudo
leaks() {
    local f bad=0
    for f in "$OUT/waf/norns" "$OUT/waf/libzyxdrasil-home-we.so" "$OUT/waf/plugin_rack" "$OUT/waf/daw_bridge" \
        "$OUT/daw-plugin/Zyxdrasil.clap" "$OUT"/daw-plugin/Zyxdrasil.vst3/Contents/*-linux/Zyxdrasil.so \
        "$OUT/daw-plugin/Zyxdrasil.lv2/Zyxdrasil_dsp.so"; do
        [ -f "$f" ] || { echo "not built: $f"; return 1; }
        if grep -qa -- "$REPO" "$f"; then echo "the build folder is in $f"; bad=1; fi
        if grep -qa "$HOME" "$f"; then echo "the home folder is in $f"; bad=1; fi
        if grep -qaw sudo "$f"; then echo "sudo is in $f"; bad=1; fi
    done
    return $bad
}
[ $NO_BUILD -eq 1 ] || run "no build paths or sudo in the programs" leaks

# the virtual grid and arc are only in a debug build (linux/build.sh --debug): a release
# has none of their code, nor the window's words for them
devices_only_in_debug() {
    local kind has=0
    kind="$(cat "$OUT/waf/build-kind" 2>/dev/null)" || { echo "no build/waf/build-kind: run linux/build.sh"; return 1; }
    if nm -D "$OUT/waf/norns" | grep -q ' T monome_platform_get_dev_serial$' ||
        grep -qa 'Zyxdrasil grid\|virtual grid' "$OUT/waf/norns"; then
        has=1
    fi
    echo "a $kind build; the virtual devices: $has"
    case "$kind" in
    debug) [ $has -eq 1 ] ;;
    release) [ $has -eq 0 ] ;;
    *) false ;;
    esac
}
[ $NO_BUILD -eq 1 ] || run "virtual grid and arc only in a debug build" devices_only_in_debug

if [ -n "$VERDANDI" ]; then
    run "no Verdandi code" python3 linux/check-provenance.py --verdandi "$VERDANDI" --lines \
        patches src lua linux wscript readme.md .github
else
    echo "skip  no Verdandi code (give --verdandi <checkout>)"
fi

[ $fails -eq 0 ] && echo "all passed" || echo "$fails failed"
exit $((fails != 0))
