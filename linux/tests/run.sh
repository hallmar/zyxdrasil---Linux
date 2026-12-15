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

# the INPUT switch: which ports each mode plugs into norns' input
run "input switch: the ports" sh -c "cc -std=gnu11 -Wall -Wextra -Werror -I src/audio \
    linux/tests/route_test.c src/audio/route.c -o '$T/route' && '$T/route'"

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

if [ $NO_BUILD -eq 1 ]; then
    echo "skip  /home/we, build paths (--no-build)"
elif [ -f "$OUT/waf/libzyxdrasil-home-we.so" ]; then
    run "/home/we" bash linux/tests/home_we_test.sh "$OUT/waf/libzyxdrasil-home-we.so"
else
    echo "FAIL  /home/we: not built (linux/build.sh)"
    fails=$((fails + 1))
fi

# the programs carry no path of the computer they were built on, and no sudo
leaks() {
    local f bad=0
    for f in "$OUT/waf/norns" "$OUT/waf/libzyxdrasil-home-we.so" "$OUT/waf/plugin_rack"; do
        [ -f "$f" ] || { echo "not built: $f"; return 1; }
        if grep -qa -- "$REPO" "$f"; then echo "the build folder is in $f"; bad=1; fi
        if grep -qa "$HOME" "$f"; then echo "the home folder is in $f"; bad=1; fi
        if grep -qaw sudo "$f"; then echo "sudo is in $f"; bad=1; fi
    done
    return $bad
}
[ $NO_BUILD -eq 1 ] || run "no build paths or sudo in the programs" leaks

if [ -n "$VERDANDI" ]; then
    run "no Verdandi code" python3 linux/check-provenance.py --verdandi "$VERDANDI" --lines \
        patches src lua linux wscript readme.md .github
else
    echo "skip  no Verdandi code (give --verdandi <checkout>)"
fi

[ $fails -eq 0 ] && echo "all passed" || echo "$fails failed"
exit $((fails != 0))
