#!/bin/bash
# setup-deps.sh: what Skuld (norns on linux) needs to build and run, on Linux Mint 22 /
# Ubuntu 24.04 (and Debian-like systems with the same packages). see readme-linux.md.
#
#   - the distribution's packages (apt, asks for your password): compilers, the libraries
#     norns links, SuperCollider with sc3-plugins, PipeWire's jack library
#   - waf 2.1 (the bundled waf 2.0 needs python's removed `imp` module) in deps/linux/bin
#   - libmonome (not packaged), if it is not installed yet: into /usr/local
#   - with --maiden: maiden (the web editor, script catalog, REPLs) and the script builder,
#     into <norns home>/maiden; needs go (apt) and node 16 (downloaded, checked)
#   - the submodules (DPF for the plugin, softcut, link, ...)
#   - for scripts that call helper programs (zyxdrasil: waveforms, auto slices, cpu meter):
#     aubio-tools, sox and go (apt), audiowaveform (BBC's .deb, checked); linux/build.sh then
#     builds the scripts' Go helpers for this computer
#
# usage: linux/setup-deps.sh [--maiden] [--no-apt]

set -eu
# as yourself: it asks for your password (sudo) only for apt and /usr/local. run as root, it
# leaves the checkout's files (submodules, deps/) owned by root and maiden in /root/norns
if [ "$(id -u)" -eq 0 ]; then
    echo "setup-deps.sh: run it as yourself, without sudo (it asks for your password when it needs to)"
    exit 1
fi
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DEPS="$REPO/deps/linux"
SRC="$DEPS/src"
NORNS_HOME="${NORNS_HOME:-$HOME/norns}"
J=$(nproc)

MAIDEN=0
APT=1
for a in "$@"; do
    case "$a" in
    --maiden) MAIDEN=1 ;;
    --no-apt) APT=0 ;;
    *) echo "usage: $0 [--maiden] [--no-apt]"; exit 1 ;;
    esac
done

# exact sources of what is built here (linux/make-release.sh reads these lines too)
WAF_VERSION=2.1.9
WAF_SHA256=e235eeac6d34f039834e355a738298416a92a17defd1b6e1eae48488ba4a6864 # waf-2.1.9
LIBMONOME_COMMIT=9055ea22fd824839be821c10f6e9b13e9d2aa3cd
MAIDEN_COMMIT=2e64f7d59284962ac68055dd556e3fd8515462f8
# maiden's web app (react-scripts 1.x) needs the node its own tooling pins
NODE_VERSION=v16.20.2
# the script builder in maiden (linux/blocks, linux/install-blocks.sh): npm packages, by checksum
BLOCKLY_VERSION=13.3.0
BLOCKLY_SHA256=4b1ff98578bc8f4dbee81fa14ed00bf466b621b680da26f9dceaf29b4eda8e84
FENGARI_WEB_VERSION=0.1.4
FENGARI_WEB_SHA256=ad9dc3038acf2e2ca0d25ceebcb1607aea4e21892b7bf2b529cf54426f205fdb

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
        libsamplerate0-dev libreadline-dev libncurses-dev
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

if [ $MAIDEN -eq 1 ]; then
    echo "== maiden"
    M="$NORNS_HOME/maiden"
    if [ ! -x "$M/maiden" ]; then
        cd "$SRC"
        if [ ! -x node16/bin/node ]; then
            case "$(uname -m)" in aarch64) NODE_ARCH=arm64 ;; *) NODE_ARCH=x64 ;; esac
            F="node-$NODE_VERSION-linux-$NODE_ARCH.tar.xz"
            curl -sSfLO "https://nodejs.org/dist/$NODE_VERSION/$F"
            curl -sSfL "https://nodejs.org/dist/$NODE_VERSION/SHASUMS256.txt" | grep " $F\$" | sha256sum -c -
            mkdir -p node16 && tar xJf "$F" -C node16 --strip-components 1 && rm "$F"
        fi
        [ -d maiden ] || clone_at https://github.com/monome/maiden.git maiden "$MAIDEN_COMMIT"
        # --host: listen on 127.0.0.1 only (maiden edits files and fronts code-running REPLs)
        git -C maiden apply --check "$REPO/linux/patches/maiden-host-flag.patch" 2>/dev/null &&
            git -C maiden apply "$REPO/linux/patches/maiden-host-flag.patch"
        (cd maiden && GOFLAGS=-mod=mod go build -trimpath -ldflags="-X github.com/monome/maiden/cmd.version=$(git describe --tags 2>/dev/null || echo head)-linux" -o maiden .)
        (cd maiden/web && PATH="$SRC/node16/bin:$PATH" npx -y yarn@1.22.22 install --frozen-lockfile &&
            PATH="$SRC/node16/bin:$PATH" npx -y yarn@1.22.22 build)
        mkdir -p "$M/app" "$M/dist/sources"
        cp maiden/maiden maiden/maiden.yaml "$M/"
        rm -rf "$M/app/build" && cp -R maiden/web/build "$M/app/"
        cp maiden/sources/*.json "$M/dist/sources/"
    fi

    echo "== script builder (blockly $BLOCKLY_VERSION, fengari-web $FENGARI_WEB_VERSION)"
    cd "$SRC"
    npm_package() { # <name> <version> <sha256>: the npm tarball, checked, unpacked in <name>-<version>
        [ -d "$1-$2" ] && return
        local f="$1-$2.tgz"
        curl -sSfLO "https://registry.npmjs.org/$1/-/$f"
        echo "$3  $f" | sha256sum -c -
        mkdir -p "$1-$2" && tar xzf "$f" -C "$1-$2" --strip-components 1 && rm "$f"
    }
    npm_package blockly "$BLOCKLY_VERSION" "$BLOCKLY_SHA256"
    npm_package fengari-web "$FENGARI_WEB_VERSION" "$FENGARI_WEB_SHA256"
    bash "$REPO/linux/install-blocks.sh" "$M" "$SRC/blockly-$BLOCKLY_VERSION" "$SRC/fengari-web-$FENGARI_WEB_VERSION"
fi

echo "== done. build: $REPO/linux/build.sh"
