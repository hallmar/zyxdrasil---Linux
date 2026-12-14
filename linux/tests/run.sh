#!/bin/bash
# run.sh: the tests that need no build of Zyxdrasil itself, from any folder:
#   linux/tests/run.sh
# needs: a C compiler, pkg-config, lua5.3 (with liblua5.3-dev), libcairo2-dev and
# libsamplerate0-dev, libudev-dev, and the CLAP SDK (third-party/clap). the grid test also needs libmonome (linux/setup-deps.sh installs it),
# the CLAP test the build (linux/build.sh), the Zyxdrasil build go: each is skipped without it.
# CI runs this too (.github/workflows/linux-test.yml).

set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO"
L=matron/src/platform/linux
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
FAILED=()

# run <name> <command...>: the command's last line is shown, its exit status counts
run() {
    local name="$1" out
    shift
    if out="$("$@" 2>&1)"; then
        printf '  ok    %-20s %s\n' "$name" "$(printf '%s\n' "$out" | tail -1)"
    else
        printf '  FAIL  %-20s\n' "$name"
        printf '%s\n' "$out" | tail -20 | sed 's/^/        /'
        FAILED+=("$name")
    fi
}

# build <name> <cc args...>: compiles $T/<name>, or records the failure. BUILD_CC: another
# compiler (C++ tests)
build() {
    local name="$1"
    shift
    if ! ${BUILD_CC:-cc -std=gnu11} -Wall -Wextra "$@" -o "$T/$name" 2> "$T/$name.log"; then
        printf '  FAIL  %-20s does not compile\n' "$name"
        sed 's/^/        /' "$T/$name.log" | tail -20
        FAILED+=("$name")
        return 1
    fi
}

echo "C:"
build device_skin -I $L linux/tests/device_skin_test.c $L/device_skin.c $L/vgrid_skin.c $L/varc_skin.c \
    $L/vkeys_skin.c $L/vcrow_skin.c $L/skin_theme.c $(pkg-config --cflags --libs cairo) -lm &&
    run device_skin "$T/device_skin"
build window_keys -I $L linux/tests/window_keys_test.c $L/window_keys.c && run window_keys "$T/window_keys"
BUILD_CC="c++ -std=gnu++17" build clock_time -DNORNS_LINUX_PC -I matron/src linux/tests/clock_time_test.cc \
    -lpthread && run clock_time "$T/clock_time"
build dust_import -I $L linux/tests/dust_import_test.c $L/dust_import.c && run dust_import "$T/dust_import"
build nb_adapter -I linux linux/tests/nb_adapter_test.c linux/nb_adapter.c \
    $(pkg-config --cflags --libs samplerate) -lm && run nb_adapter "$T/nb_adapter"
build vcrow -I $L $(pkg-config --cflags lua5.3) linux/tests/vcrow_test.c $L/vcrow_sim.c $L/vcrow_device.c \
    $(pkg-config --libs lua5.3) -lm && run vcrow "$T/vcrow"
# libmonome: where linux/setup-deps.sh installs it (its waf picks lib or lib64)
MONOME_LIB=""
for d in /usr/local/lib64 /usr/local/lib /usr/lib/x86_64-linux-gnu /usr/lib; do
    [ -e "$d/libmonome.so.1" ] && MONOME_LIB="$d" && break
done
if [ -n "$MONOME_LIB" ]; then
    # monome_serial.c: matron's own serial lookup, which lets libmonome open the virtual devices
    build vgrid -I $L -I /usr/local/include linux/tests/vgrid_test.c $L/vgrid_proto.c $L/vgrid_device.c \
        $L/monome_serial.c -L "$MONOME_LIB" -l:libmonome.so.1 -ludev && run vgrid env LD_LIBRARY_PATH="$MONOME_LIB" "$T/vgrid"
else
    echo "  skip  vgrid                (no libmonome)"
fi
if [ -f build/plugin/Zyxdrasil.clap ]; then
    build plugin_clap -I third-party/DPF/distrho/src linux/tests/plugin_clap_test.c -ldl -lm &&
        run plugin_clap "$T/plugin_clap" build/plugin/Zyxdrasil.clap
else
    echo "  skip  plugin_clap          (no build/plugin/Zyxdrasil.clap)"
fi

# the CLAP plugin host's core, with a test instrument; a copy of it named Zyxdrasil.clap
# stands for Zyxdrasil's own plugin, which a scan leaves out
CLAP_SDK="-I third-party/clap/include"
if [ -f third-party/clap/include/clap/clap.h ]; then
    mkdir -p "$T/clap" &&
        build rack_test_synth -shared -fPIC $CLAP_SDK linux/tests/rack_test_synth.c -lm &&
        mv "$T/rack_test_synth" "$T/clap/test.clap" && cp "$T/clap/test.clap" "$T/clap/Zyxdrasil.clap" &&
        build rack_host -I linux/rack $CLAP_SDK linux/tests/rack_host_test.c linux/rack/rack_host.c \
            -ldl -lm -lpthread && run rack_host "$T/rack_host" "$T/clap"
else
    echo "  skip  rack_host            (no third-party/clap: git submodule update --init)"
fi

echo "zyxdrasil:"
# the import from a Zyxdrasil checkout, and the oscnotify wrapper
run zyxdrasil_ship bash linux/tests/zyxdrasil_ship_test.sh
# the shipped script's programs, built (needs go, and the Go modules: the module proxy or Go's
# cache)
if command -v go >/dev/null; then
    run zyxdrasil_build bash -c 'linux/build-zyxdrasil.sh "$1/zyxdrasil" &&
        for h in aubiogo/aubiogo acrostic/acrostic oscconnect/oscconnect osccpu/osccpu oscnotify/oscnotify oscnotify/oscnotify.bin; do
            [ -x "$1/zyxdrasil/lib/$h" ] || { echo "no $h"; exit 1; }
        done && echo "5 programs and the oscnotify wrapper"' _ "$T"
else
    echo "  skip  zyxdrasil_build      (no go)"
fi

echo "lua:"
for t in menu_pages input_modes output_fader device_slots fileselect_finder only_zyxdrasil look_menu \
    plugin_menu; do
    run "$t" lua5.3 "linux/tests/${t}_test.lua"
done
run keyboard_hardware env NORNS_HARDWARE_KEYS=1 lua5.3 linux/tests/keyboard_hardware_test.lua
mkdir -p "$T/home"
run virtual_home env HOME="$T/home" lua5.3 linux/tests/virtual_home_test.lua lua/core/virtual_home.lua
run norns_lua ./test-lua.sh

if [ ${#FAILED[@]} -gt 0 ]; then
    echo "failed: ${FAILED[*]}"
    exit 1
fi
echo "all passed"
