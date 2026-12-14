#!/bin/bash
# setup-deps.sh: what Zyxdrasil for linux needs to build and run, on Linux Mint 22 /
# Ubuntu 24.04 (and Debian-like systems with the same packages). see BUILDING.md.
#
#   - the distribution's packages (apt, asks for your password): compilers, the libraries
#     norns links, SuperCollider with sc3-plugins, PipeWire's jack library
#   - waf 2.1 (the bundled waf 2.0 needs python's removed `imp` module) in deps/linux/bin
#   - libmonome (not packaged), if it is not installed yet: into /usr/local
#   - the submodules (DPF for the plugin, softcut, link, ...)
#   - for Zyxdrasil's programs (waveforms, auto slices, cpu meter, live reload): aubio-tools,
#     sox and go (apt), audiowaveform (BBC's .deb, checked); linux/build.sh then builds
#     Zyxdrasil's Go programs for this computer (linux/build-zyxdrasil.sh)
#
# usage: linux/setup-deps.sh [--no-apt]

set -eu
# as yourself: it asks for your password (sudo) only for apt and /usr/local. run as root, it
# leaves the checkout's files (submodules, deps/) owned by root
if [ "$(id -u)" -eq 0 ]; then
    echo "setup-deps.sh: run it as yourself, without sudo (it asks for your password when it needs to)"
    exit 1
fi
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DEPS="$REPO/deps/linux"
SRC="$DEPS/src"
J=$(nproc)

APT=1
for a in "$@"; do
    case "$a" in
    --no-apt) APT=0 ;;
    *) echo "usage: $0 [--no-apt]"; exit 1 ;;
    esac
done

# exact sources of what is built here (linux/make-release.sh reads these lines too)
WAF_VERSION=2.1.9
WAF_SHA256=e235eeac6d34f039834e355a738298416a92a17defd1b6e1eae48488ba4a6864 # waf-2.1.9
LIBMONOME_COMMIT=9055ea22fd824839be821c10f6e9b13e9d2aa3cd

mkdir -p "$DEPS/bin" "$SRC"

# a repository at one commit (with its submodules), shallow
clone_at() {
    git init -q "$2"
    git -C "$2" remote add origin "$1"
    git -C "$2" fetch -q --depth 1 origin "$3"
    git -C "$2" checkout -q FETCH_HEAD
    git -C "$2" submodule -q update --init --recursive --depth 1
}

# sudo drops the environment: DEBIAN_FRONTEND=noninteractive (CI: no questions, e.g.
# jackd2's realtime one) is passed on to apt
APT_GET=(sudo apt-get)
[ -n "${DEBIAN_FRONTEND:-}" ] && APT_GET=(sudo env DEBIAN_FRONTEND="$DEBIAN_FRONTEND" apt-get)

if [ $APT -eq 1 ]; then
    echo "== packages (apt)"
    PKGS=(
        build-essential git curl pkg-config python3
        libasound2-dev libudev-dev libevdev-dev liblo-dev libcairo2-dev liblua5.3-dev lua5.3
        libavahi-compat-libdnssd-dev libsndfile1-dev libjack-jackd2-dev libsdl2-dev libnng-dev
        libsamplerate0-dev libreadline-dev libncurses-dev libx11-dev
        supercollider-language supercollider-server sc3-plugins-server sc3-plugins-language
        jackd2 pipewire-jack
        aubio-tools golang-go sox
    )
    "${APT_GET[@]}" install -y "${PKGS[@]}"
fi

# audiowaveform (waveforms in zyxdrasil): not in Ubuntu; BBC's release has no Ubuntu .deb,
# but its Debian 13 one needs exactly noble's libraries (boost 1.83, libgd3, libmad0, ...)
AUDIOWAVEFORM_DEB_VERSION=1.10.2-1-13
AUDIOWAVEFORM_SHA256_amd64=4208706c6ae5ffb5761dddf8294eaf648c7ba9fb4d6fc6ec9f021d1bb109ea6e
AUDIOWAVEFORM_SHA256_arm64=9c7ef10c97ef86422192583ac108d66d1a7ee6f29f049b28a3bb7f88b67ec0d1
echo "== audiowaveform"
if command -v audiowaveform >/dev/null 2>&1; then
    echo "already installed: $(command -v audiowaveform)"
elif [ $APT -eq 0 ]; then
    echo "skipped (--no-apt): waveforms stay off"
else
    ARCH=$(dpkg --print-architecture)
    SUM_VAR="AUDIOWAVEFORM_SHA256_$ARCH"
    if [ -z "${!SUM_VAR:-}" ]; then
        echo "no audiowaveform .deb for $ARCH: waveforms stay off"
    else
        F="audiowaveform_${AUDIOWAVEFORM_DEB_VERSION}_$ARCH.deb"
        mkdir -p "$DEPS/pkg"
        if [ ! -f "$DEPS/pkg/$F" ]; then
            curl -sSfL -o "$DEPS/pkg/$F.part" \
                "https://github.com/bbc/audiowaveform/releases/download/${AUDIOWAVEFORM_DEB_VERSION%%-*}/$F"
            echo "${!SUM_VAR}  $DEPS/pkg/$F.part" | sha256sum -c -
            mv "$DEPS/pkg/$F.part" "$DEPS/pkg/$F"
        fi
        "${APT_GET[@]}" install -y "$DEPS/pkg/$F"
    fi
fi

echo "== submodules"
git -C "$REPO" submodule update --init --recursive

echo "== waf $WAF_VERSION"
if [ ! -x "$DEPS/bin/waf" ]; then
    curl -sSfL -o "$DEPS/bin/waf.part" "https://waf.io/waf-$WAF_VERSION"
    echo "$WAF_SHA256  $DEPS/bin/waf.part" | sha256sum -c -
    chmod +x "$DEPS/bin/waf.part" && mv "$DEPS/bin/waf.part" "$DEPS/bin/waf"
fi

echo "== libmonome"
have_monome() {
    for d in /usr/include /usr/local/include; do [ -f "$d/monome.h" ] && return 0; done
    return 1
}
if have_monome; then
    echo "installed"
else
    cd "$SRC"
    [ -d libmonome ] || clone_at https://github.com/monome/libmonome.git libmonome "$LIBMONOME_COMMIT"
    cd libmonome
    # libmonome's own waf
    python3 ./waf configure --prefix=/usr/local --enable-embedded-protos
    python3 ./waf -j "$J"
    sudo python3 ./waf install
    sudo ldconfig
fi

echo "== done. build: $REPO/linux/build.sh"
