#!/bin/bash
# setup-deps.sh: everything Zyxdrasil for Linux needs before linux/build.sh, on Ubuntu 24.04
# or Linux Mint 22. Run it once as yourself; it asks for your password (sudo) for apt and
# for installing libmonome into /usr/local, and for nothing else.
#
#   linux/setup-deps.sh [--no-apt]     (--no-apt: skip what needs apt)
#
#   1. packages from the distribution (apt): compilers and the libraries norns links,
#      SDL and cairo for the window, X11 for a plugin's own window, SuperCollider with
#      sc3-plugins, PipeWire's JACK (and
#      the JACK tools, jackd2: the launcher uses jack_lsp), and
#      what Zyxdrasil's programs use (aubio-tools, sox, go)
#   2. audiowaveform (Zyxdrasil's waveforms): BBC's Debian 13 .deb, checked by its sha256;
#      Ubuntu has none, and this one needs exactly the libraries 24.04 has
#   3. third-party/norns (monome/norns v3.0.2) and its own submodules, third-party/clap
#      (the CLAP SDK's headers, for the plugin host) and third-party/DPF (the DAW plugin)
#   4. waf 2.1.9 in deps/linux/bin, checked by its sha256 (norns' own waf 2.0 doesn't run on
#      Python 3.12)
#   5. libmonome (norns' grid and arc library, not packaged), at a fixed commit, if
#      /usr/local or /usr doesn't have it yet

set -eu

if [ "$(id -u)" = 0 ]; then
    # as root, the submodule and deps/ would belong to root
    echo "setup-deps: run it without sudo; it asks for your password when it needs it" >&2
    exit 1
fi

USE_APT=yes
case "${1:-}" in
    "") ;;
    --no-apt) USE_APT=no ;;
    *) echo "usage: $0 [--no-apt]" >&2; exit 2 ;;
esac

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$REPO/deps/linux"

# what is fetched, exactly
WAF_RELEASE=2.1.9
WAF_SUM=e235eeac6d34f039834e355a738298416a92a17defd1b6e1eae48488ba4a6864
LIBMONOME_AT=9055ea22fd824839be821c10f6e9b13e9d2aa3cd
AUDIOWAVEFORM_RELEASE=1.10.2
AUDIOWAVEFORM_DEB=1.10.2-1-13
AUDIOWAVEFORM_SUM_amd64=4208706c6ae5ffb5761dddf8294eaf648c7ba9fb4d6fc6ec9f021d1bb109ea6e
AUDIOWAVEFORM_SUM_arm64=9c7ef10c97ef86422192583ac108d66d1a7ee6f29f049b28a3bb7f88b67ec0d1

step() { printf '\nsetup-deps: %s\n' "$*"; }

# a download that is kept only when its sha256 is the expected one
fetch_checked() { # url, sha256, file
    curl --fail --silent --show-error --location --output "$3.part" "$1"
    if ! echo "$2  $3.part" | sha256sum --check --status; then
        rm -f "$3.part"
        echo "setup-deps: $1 is not the expected file (sha256)" >&2
        exit 1
    fi
    mv "$3.part" "$3"
}

# apt through sudo; sudo drops the environment, so a noninteractive CI run passes it on
apt_install() {
    if [ -n "${DEBIAN_FRONTEND:-}" ]; then
        sudo env DEBIAN_FRONTEND="$DEBIAN_FRONTEND" apt-get install -y "$@"
    else
        sudo apt-get install -y "$@"
    fi
}

if [ "$USE_APT" = yes ]; then
    step "packages (apt)"
    apt_install \
        build-essential pkg-config python3 git curl rsync patch \
        libasound2-dev libudev-dev libevdev-dev liblo-dev liblua5.3-dev lua5.3 \
        libavahi-compat-libdnssd-dev libsndfile1-dev libjack-jackd2-dev libnng-dev \
        libglib2.0-dev libsdl2-dev libcairo2-dev fonts-dejavu-core libx11-dev libsamplerate0-dev \
        supercollider-language supercollider-server sc3-plugins-language sc3-plugins-server \
        pipewire-jack wireplumber jackd2 \
        aubio-tools sox golang-go

    step "audiowaveform"
    if command -v audiowaveform >/dev/null; then
        echo "already there: $(command -v audiowaveform)"
    else
        arch="$(dpkg --print-architecture)"
        sum_name="AUDIOWAVEFORM_SUM_$arch"
        if [ -z "${!sum_name:-}" ]; then
            echo "none for $arch: Zyxdrasil shows no waveforms"
        else
            deb="$TOOLS/pkg/audiowaveform_${AUDIOWAVEFORM_DEB}_$arch.deb"
            mkdir -p "$TOOLS/pkg"
            [ -f "$deb" ] || fetch_checked \
                "https://github.com/bbc/audiowaveform/releases/download/$AUDIOWAVEFORM_RELEASE/$(basename "$deb")" \
                "${!sum_name}" "$deb"
            apt_install "$deb"
        fi
    fi
else
    step "packages and audiowaveform: skipped (--no-apt)"
fi

step "monome/norns (third-party/norns), the CLAP SDK (third-party/clap), DPF (third-party/DPF)"
git -C "$REPO" submodule update --init --recursive third-party/norns
git -C "$REPO" submodule update --init third-party/clap
# DPF for the DAW plugin; its own submodule (pugl) is for plugin windows, which it has none of
git -C "$REPO" submodule update --init third-party/DPF

step "waf $WAF_RELEASE"
mkdir -p "$TOOLS/bin"
if [ -x "$TOOLS/bin/waf" ]; then
    echo "already there"
else
    fetch_checked "https://waf.io/waf-$WAF_RELEASE" "$WAF_SUM" "$TOOLS/bin/waf"
    chmod 755 "$TOOLS/bin/waf"
fi

step "libmonome"
if [ -f /usr/local/include/monome.h ] || [ -f /usr/include/monome.h ]; then
    echo "already there"
else
    src="$TOOLS/src/libmonome"
    if [ ! -d "$src/.git" ]; then
        mkdir -p "$TOOLS/src"
        git clone --quiet https://github.com/monome/libmonome.git "$src"
    fi
    git -C "$src" -c advice.detachedHead=false checkout --quiet "$LIBMONOME_AT"
    # with libmonome's own waf
    (
        cd "$src"
        python3 ./waf configure --prefix=/usr/local --enable-embedded-protos
        python3 ./waf build -j "$(nproc)"
        sudo python3 ./waf install
    )
    sudo ldconfig
fi

step "done. next: linux/build.sh, then linux/zyxdrasil.sh"
