#!/bin/bash
# linux/make-release.sh: the release files, into dist/:
#   zyxdrasil_<arch>.deb                      the installer (Ubuntu 24.04, Linux Mint 22):
#                                             Zyxdrasil, norns, the DAW plugin, a menu entry;
#                                             apt brings what it needs (SuperCollider, ...)
#   Zyxdrasil-linux-<machine>-plugins.tar.gz  the DAW plugin on its own (VST3, CLAP, LV2)
#   SHA256SUMS-linux.txt                      the checksums of both
# The names carry no version (it's in the package, from linux/VERSION), so the newest
# release's files are always at github.com/<owner>/<repo>/releases/latest/download/<name>.
#
#   linux/make-release.sh [--no-build]
#     --no-build  package build/ as it is (it must be a release build: build/waf/build-kind)
#
# A release is built without --debug: no virtual grid or arc. Needs what
# linux/setup-deps.sh installs. See BUILDING.md.
#
# In the package, /opt/zyxdrasil is laid out as a checkout, so the launcher runs from it
# unchanged:
#   /opt/zyxdrasil/linux/zyxdrasil.sh, VERSION   the launcher (/usr/bin/zyxdrasil runs it)
#   /opt/zyxdrasil/build/waf/                    norns, the /home/we library, plugin_rack,
#                                                daw_bridge
#   /opt/zyxdrasil/build/norns-src/              norns' Lua (with ours), SuperCollider
#                                                classes, fonts: what runs, not the C source
#   /opt/zyxdrasil/build/zyxdrasil/              the Zyxdrasil script and its programs
#   /opt/zyxdrasil/lib, bin                      libmonome, audiowaveform (Ubuntu has
#                                                neither)
# Everything there belongs to root: the app can't change it.

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(tr -d ' \n' < "$REPO/linux/VERSION")"
ARCH="$(dpkg --print-architecture)"
MACHINE="$(uname -m)"
DIST="$REPO/dist"
STAGE="$REPO/build/release"
B="$REPO/build"

BUILD=1
case "${1:-}" in
    --no-build) BUILD=0 ;;
    "") ;;
    *)
        echo "usage: $0 [--no-build]" >&2
        exit 2
        ;;
esac

fail() {
    echo "make-release: $*" >&2
    exit 1
}

# every file in the release carries the last commit's time (the same files from the same
# commit)
export SOURCE_DATE_EPOCH="$(git -C "$REPO" log -1 --format=%ct 2>/dev/null || date +%s)"

echo "== Zyxdrasil $VERSION ($ARCH)"
cd "$REPO"
if [ $BUILD -eq 1 ]; then
    # the plugin anew: make doesn't see a new version (linux/VERSION) in its flags
    rm -rf "$B/daw-plugin"
    linux/build.sh
fi
[ "$(cat "$B/waf/build-kind" 2>/dev/null)" = release ] ||
    fail "build/ isn't a release build (build/waf/build-kind): run linux/build.sh, without --debug"
for f in waf/norns waf/libzyxdrasil-home-we.so waf/plugin_rack waf/daw_bridge \
    norns-src/lua/core/norns.lua zyxdrasil/zyxdrasil.lua \
    daw-plugin/Zyxdrasil.clap daw-plugin/Zyxdrasil.vst3 daw-plugin/Zyxdrasil.lv2/manifest.ttl; do
    [ -e "$B/$f" ] || fail "no build/$f (build first, or leave out --no-build)"
done
cmp -s zyxdrasil/.source "$B/zyxdrasil/.source" ||
    fail "build/zyxdrasil isn't from the Zyxdrasil in zyxdrasil/: run linux/build.sh"
ZYX_COMMIT="$(sed -n 's/^commit //p' zyxdrasil/.source)"

rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST"

#### the package's files

ROOT="$STAGE/deb"
OPT="$ROOT/opt/zyxdrasil"
mkdir -p "$OPT/linux" "$OPT/build/waf" "$OPT/build/norns-src/sc" "$OPT/build/norns-src/update" \
    "$OPT/lib" "$OPT/bin"

install -m 755 linux/zyxdrasil.sh "$OPT/linux/"
install -m 644 linux/VERSION "$OPT/linux/"
for f in norns plugin_rack daw_bridge; do
    install -m 755 "$B/waf/$f" "$OPT/build/waf/"
done
install -m 644 "$B/waf/libzyxdrasil-home-we.so" "$OPT/build/waf/"
# norns' tree as it runs: matron reads lua/ and resources/ (fonts), sclang sc/core and
# sc/engines, scripts ask for update/version.txt
cp -R "$B/norns-src/lua" "$B/norns-src/resources" "$OPT/build/norns-src/"
cp -R "$B/norns-src/sc/core" "$B/norns-src/sc/engines" "$OPT/build/norns-src/sc/"
cp "$B/norns-src/update/version.txt" "$OPT/build/norns-src/update/"
cp -R "$B/zyxdrasil" "$OPT/build/zyxdrasil"

# libmonome (USB grids and arcs): Ubuntu has no package of it, so the one norns was linked
# with comes along. The launcher puts /opt/zyxdrasil/lib first in the library path
MONOME="$(ldd "$B/waf/norns" | awk '$1 == "libmonome.so.1" { print $3 }')"
[ -n "$MONOME" ] && [ -f "$MONOME" ] || fail "libmonome.so.1 not found (linux/setup-deps.sh builds it)"
install -m 644 "$(readlink -f "$MONOME")" "$OPT/lib/libmonome.so.1"

# audiowaveform (Zyxdrasil's waveforms): BBC's build that linux/setup-deps.sh installs.
# The launcher puts /opt/zyxdrasil/bin last in PATH, so an audiowaveform of the system's
# own comes first
AW="$(command -v audiowaveform || true)"
[ -n "$AW" ] || fail "no audiowaveform (linux/setup-deps.sh installs it)"
install -m 755 "$AW" "$OPT/bin/audiowaveform"
AW_VERSION="$("$AW" --version 2>&1 | grep -o '[0-9][0-9.]*' | head -1)"

# Zyxdrasil's programs: exactly one for each lib/<name>/ with a go.mod, as
# linux/build-zyxdrasil.sh builds them
is_elf() { [ "$(head -c 4 "$1" | od -An -tx1 | tr -d ' \n')" = 7f454c46 ]; }
elf_files() { # the programs and libraries under $1 (and what else find is given)
    local f
    find "$@" -type f | while read -r f; do
        if is_elf "$f"; then echo "$f"; fi
    done
}
ZYX_PROGRAMS="$(elf_files "$OPT/build/zyxdrasil")"
HELPERS=""
for d in "$OPT/build/zyxdrasil"/lib/*/; do
    if [ -f "$d/go.mod" ]; then HELPERS="$HELPERS $(basename "$d")"; fi
done
HELPERS="${HELPERS# }"
EXPECTED=""
for h in $HELPERS; do EXPECTED="$EXPECTED$OPT/build/zyxdrasil/lib/$h/$h"$'\n'; done
[ "$(echo "$ZYX_PROGRAMS" | sort)" = "$(printf '%s' "$EXPECTED" | sort)" ] ||
    fail "expected Zyxdrasil's programs ($HELPERS), found: $ZYX_PROGRAMS"

# the DAW plugin, where DAWs look on every Linux system
mkdir -p "$ROOT/usr/lib/vst3" "$ROOT/usr/lib/clap" "$ROOT/usr/lib/lv2"
cp -R "$B/daw-plugin/Zyxdrasil.vst3" "$ROOT/usr/lib/vst3/"
install -m 755 "$B/daw-plugin/Zyxdrasil.clap" "$ROOT/usr/lib/clap/"
cp -R "$B/daw-plugin/Zyxdrasil.lv2" "$ROOT/usr/lib/lv2/"

# the command, the menu entry, the icon
mkdir -p "$ROOT/usr/bin" "$ROOT/usr/share/applications" "$ROOT/usr/share/icons/hicolor/256x256/apps"
cat > "$ROOT/usr/bin/zyxdrasil" <<'END'
#!/bin/sh
# Zyxdrasil: its home is ~/zyxdrasil; zyxdrasil --terminal for norns' Lua prompt
exec /opt/zyxdrasil/linux/zyxdrasil.sh "$@"
END
chmod 755 "$ROOT/usr/bin/zyxdrasil"
cat > "$ROOT/usr/share/applications/zyxdrasil.desktop" <<'END'
[Desktop Entry]
Type=Application
Name=Zyxdrasil
GenericName=Tracker
Comment=Zyxdrasil, the tracker for norns, on this computer
Exec=zyxdrasil
Icon=zyxdrasil
StartupWMClass=zyxdrasil
Terminal=false
Categories=AudioVideo;Audio;Music;
END
install -m 644 linux/zyxdrasil-icon.png "$ROOT/usr/share/icons/hicolor/256x256/apps/zyxdrasil.png"

# no symbols in what ships (nor the paths in them). Zyxdrasil's Go programs are built
# without them already, and stay as built
elf_files "$ROOT" ! -path "$OPT/build/zyxdrasil/*" | while read -r f; do
    case "$f" in
        *.so | *.so.* | *.clap) strip --strip-unneeded "$f" ;;
        *) strip "$f" ;;
    esac
done

# any 64-bit PC, however old: no AVX in the C and C++ programs (nothing is built with
# -march), and Zyxdrasil's Go programs (Go picks AVX as it runs) built for the baseline
if [ "$ARCH" = amd64 ]; then
    AVX="$(elf_files "$ROOT" ! -path "$OPT/build/zyxdrasil/*" | while read -r f; do
        if objdump -d --no-show-raw-insn "$f" | grep -qE '%[yz]mm'; then echo "$f"; fi
    done)"
    [ -z "$AVX" ] || fail "AVX instructions (not every x86-64 PC has them) in: $AVX"
    for f in $ZYX_PROGRAMS; do
        go version -m "$f" | grep -q 'GOAMD64=v1' || fail "$f isn't built for GOAMD64=v1"
    done
fi

# no build paths (with your user name in them) in anything that goes out
LEAKS="$(grep -rlaF -e "$REPO" -e "$HOME/" "$ROOT" || true)"
[ -z "$LEAKS" ] || fail "build paths in: $LEAKS"

#### licences

DOC="$ROOT/usr/share/doc/zyxdrasil"
L="$DOC/licenses"
mkdir -p "$L"
cp readme.md "$DOC/README.md"
N=third-party/norns
cp "$N/LICENSE.txt" "$L/norns-GPL-3.0.txt"
cp "$N/crone/softcut/LICENSE.txt" "$L/softcut-GPL-3.0.txt"
cp "$N/third-party/link/LICENSE.md" "$L/ableton-link-GPL-2.0.md"
cp "$N/third-party/lua-cjson/LICENSE" "$L/lua-cjson-MIT.txt"
cp "$N/third-party/concurrentqueue/LICENSE.md" "$L/concurrentqueue.md"
cp "$N/third-party/readerwriterqueue/LICENSE.md" "$L/readerwriterqueue.md"
cp LICENSE.txt "$L/zyxdrasil-for-linux-GPL-3.0.txt"
cp third-party/DPF/LICENSE "$L/DPF-ISC.txt"
cp third-party/clap/LICENSE "$L/CLAP-MIT.txt"
cp zyxdrasil/LICENSE "$L/zyxdrasil-GPL-3.0.txt"
cp LICENSE.txt "$L/audiowaveform-GPL-3.0.txt"
eval "$(grep -E '^LIBMONOME_AT=' linux/setup-deps.sh)"
MONOME_SRC="$REPO/deps/linux/src/libmonome"
if [ -f "$MONOME_SRC/COPYRIGHT" ]; then
    cp "$MONOME_SRC/COPYRIGHT" "$L/libmonome-ISC.txt"
else
    curl -sSfL -o "$L/libmonome-ISC.txt" \
        "https://raw.githubusercontent.com/monome/libmonome/$LIBMONOME_AT/COPYRIGHT"
fi
# Go's own (or, with Ubuntu's Go, its package's copyright file), and each Go module in
# Zyxdrasil's programs, at the versions built in (go.sum checked them)
GO_LICENSE="$(go env GOROOT)/LICENSE"
if [ ! -f "$GO_LICENSE" ]; then
    GO_PKG="$(dpkg -S "$(readlink -f "$(go env GOROOT)/bin/go")" 2>/dev/null | cut -d: -f1 | head -1)"
    GO_LICENSE="/usr/share/doc/$GO_PKG/copyright"
fi
[ -f "$GO_LICENSE" ] || fail "no licence file of Go found"
cp "$GO_LICENSE" "$L/go-BSD-3-Clause.txt"
GO_MODULES=""
for m in $(for f in $ZYX_PROGRAMS; do go version -m "$f"; done |
    awk '$1 == "dep" { print $2 "@" $3 }' | sort -u); do
    dir="$(cd "$STAGE" && GOFLAGS= go mod download -json "$m" | sed -n 's/^\t"Dir": "\(.*\)",$/\1/p')"
    [ -n "$dir" ] && [ -d "$dir" ] || fail "Go module $m: not found"
    lic="$(find "$dir" -maxdepth 1 -type f \( -iname 'LICENSE*' -o -iname 'LICENCE*' -o -iname 'COPYING*' \) | sort | head -1)"
    [ -n "$lic" ] || fail "Go module $m: no licence file"
    name="go-$(echo "$m" | tr '/@' '__').txt"
    cp "$lic" "$L/$name"
    GO_MODULES="$GO_MODULES  $m: licenses/$name
"
done
cat > "$DOC/copyright" <<END
Zyxdrasil for Linux $VERSION: the framework that runs Zyxdrasil on a Linux PC, built on
monome's norns. Not affiliated with monome.
Source: https://github.com/hallmar/zyxdrasil---Linux

this framework's own code (the window, the launcher, the plugin host, the DAW plugin and
its bridge, the changes to norns): GPL-3.0
  licenses/zyxdrasil-for-linux-GPL-3.0.txt
norns v3.0.2 (/opt/zyxdrasil/build), monome and contributors: GPL-3.0
  licenses/norns-GPL-3.0.txt; softcut: licenses/softcut-GPL-3.0.txt
  built in: Ableton Link (licenses/ableton-link-GPL-2.0.md), lua-cjson
  (licenses/lua-cjson-MIT.txt), concurrentqueue and readerwriterqueue
  (licenses/concurrentqueue.md, licenses/readerwriterqueue.md)
  its fonts: /opt/zyxdrasil/build/norns-src/resources (roboto-LICENSE.txt,
  vera-LICENSE.txt there)
the plugin host is built with the CLAP SDK's headers (MIT, Alexandre Bique and contributors)
  licenses/CLAP-MIT.txt
the DAW plugin (/usr/lib/vst3, clap, lv2) is built with DPF (ISC, Filipe Coelho)
  licenses/DPF-ISC.txt
libmonome (/opt/zyxdrasil/lib), commit $LIBMONOME_AT: ISC, William Light and contributors
  licenses/libmonome-ISC.txt
audiowaveform $AW_VERSION (/opt/zyxdrasil/bin): GPL-3.0, BBC (the build of its Debian package)
  licenses/audiowaveform-GPL-3.0.txt
Zyxdrasil (/opt/zyxdrasil/build/zyxdrasil), commit $ZYX_COMMIT: GPL-3.0, its authors
  licenses/zyxdrasil-GPL-3.0.txt
  its programs ($(echo $HELPERS | sed 's/ /, /g')) are built from its Go source, with Go
  (licenses/go-BSD-3-Clause.txt) and these Go modules:
$GO_MODULES
SuperCollider, sc3-plugins and the libraries come from the distribution (apt).
END

#### what the package depends on: from what its programs load

# library -> the Ubuntu 24.04 package that has it (a new one stops here: add it)
declare -A PKG_OF=(
    [libc.so.6]=libc6 [libm.so.6]=libc6 [libdl.so.2]=libc6 [libpthread.so.0]=libc6
    [libstdc++.so.6]=libstdc++6 [libgcc_s.so.1]=libgcc-s1
    [libSDL2-2.0.so.0]=libsdl2-2.0-0 [libjack.so.0]="libjack-jackd2-0 | libjack0"
    [libsndfile.so.1]=libsndfile1 [libasound.so.2]=libasound2t64 [libudev.so.1]=libudev1
    [libevdev.so.2]=libevdev2 [libcairo.so.2]=libcairo2 [libfreetype.so.6]=libfreetype6
    [liblua5.3.so.0]=liblua5.3-0 [liblo.so.7]=liblo7 [libnng.so.1]=libnng1
    [libdns_sd.so.1]=libavahi-compat-libdnssd1 [libsamplerate.so.0]=libsamplerate0
    [libglib-2.0.so.0]=libglib2.0-0t64 [libX11.so.6]=libx11-6
    [libmonome.so.1]=comes-along
    # audiowaveform
    [libgd.so.3]=libgd3 [libmad.so.0]=libmad0 [libid3tag.so.0]=libid3tag0
    [libboost_program_options.so.1.83.0]=libboost-program-options1.83.0
    [libboost_filesystem.so.1.83.0]=libboost-filesystem1.83.0
)
DEPS=()
add_dep() {
    local d
    for d in "${DEPS[@]}"; do [ "$d" = "$1" ] && return; done
    DEPS+=("$1")
}
while read -r f; do
    for so in $(readelf -d "$f" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'); do
        p="${PKG_OF[$so]:-}"
        [ -n "$p" ] || fail "$f needs $so: which package has it? (PKG_OF in make-release.sh)"
        [ "$p" = comes-along ] || add_dep "$p"
    done
done < <(elf_files "$ROOT")
# what the launcher and Zyxdrasil run: SuperCollider with sc3-plugins (Zyxdrasil's engine),
# PipeWire's JACK library and jack_lsp (jackd2's tools), wpctl (wireplumber: the input router
# asks it for the default input's name), pgrep and pkill (procps), flock
# (util-linux), the window's font (fonts-dejavu-core), aubioonset (aubio-tools, which
# brings the libavcodec / libavformat Zyxdrasil checks for) and sox
for p in supercollider-language supercollider-server sc3-plugins-language sc3-plugins-server \
    pipewire-jack wireplumber jackd2 procps util-linux fonts-dejavu-core aubio-tools sox; do
    add_dep "$p"
done
DEPENDS="$(IFS=,; echo "${DEPS[*]}" | sed 's/,/, /g')"

mkdir -p "$ROOT/DEBIAN"
cat > "$ROOT/DEBIAN/control" <<END
Package: zyxdrasil
Version: $VERSION
Architecture: $ARCH
Maintainer: Zyxdrasil contributors <noreply@zyxdrasil.invalid>
Installed-Size: $(du -sk --exclude=DEBIAN "$ROOT" | cut -f1)
Depends: $DEPENDS
Section: sound
Priority: optional
Homepage: https://github.com/hallmar/zyxdrasil---Linux
Description: the Zyxdrasil tracker on Linux, with a VST3 / CLAP / LV2 plugin
 Zyxdrasil is a tracker for the norns sound computer. This package runs it on a
 Linux PC: norns v3.0.2 (matron, crone, softcut, SuperCollider) in a window with
 the screen, keys and encoders. Zyxdrasil comes with the package (a new version
 of it comes as a new package), and nothing else runs; the app never uses the
 internet. A CLAP instrument can play into Zyxdrasil's input, and the DAW plugin
 (VST3, CLAP, LV2) puts Zyxdrasil into a DAW track. Built on norns by monome;
 not affiliated with monome. Start it from the menu, or with: zyxdrasil
END

DEB="$DIST/zyxdrasil_${ARCH}.deb"
# 755 / 644 whatever the umask, and every file at the commit's time
chmod -R u+rwX,go+rX,go-w "$ROOT"
find "$ROOT" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$DEB" >/dev/null
echo "make-release: $DEB"

#### the DAW plugin on its own

P="Zyxdrasil-linux-$MACHINE-plugins"
mkdir -p "$STAGE/$P"
cp -R "$ROOT/usr/lib/vst3/Zyxdrasil.vst3" "$ROOT/usr/lib/clap/Zyxdrasil.clap" \
    "$ROOT/usr/lib/lv2/Zyxdrasil.lv2" "$STAGE/$P/"
cp LICENSE.txt "$STAGE/$P/LICENSE.txt"
cp third-party/DPF/LICENSE "$STAGE/$P/LICENSE-DPF.txt"
cat > "$STAGE/$P/README.txt" <<END
Zyxdrasil $VERSION: the DAW plugin (Linux, $MACHINE)

Zyxdrasil.vst3, Zyxdrasil.clap and Zyxdrasil.lv2 are one plugin in three formats: a
stereo effect that takes MIDI. While Zyxdrasil runs on this computer, the track's sound
goes into Zyxdrasil's input and its MIDI to Zyxdrasil's "virtual" MIDI device, and
Zyxdrasil's sound comes back into the track. Without Zyxdrasil it passes the sound
through. Zyxdrasil itself is the .deb of the same release (or built from source:
BUILDING.md in the repository).

The .deb installs the plugin for everyone (/usr/lib/vst3, /usr/lib/clap, /usr/lib/lv2):
with it, you don't need this. Without it, for you alone:
  mkdir -p ~/.vst3 ~/.clap ~/.lv2
  cp -r Zyxdrasil.vst3 ~/.vst3/
  cp Zyxdrasil.clap ~/.clap/
  cp -r Zyxdrasil.lv2 ~/.lv2/
then let the DAW look for plugins again.

GPL-3.0 (LICENSE.txt); built with DPF (ISC, LICENSE-DPF.txt).
END
chmod -R u+rwX,go+rX,go-w "$STAGE/$P"
find "$STAGE/$P" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$SOURCE_DATE_EPOCH" \
    -C "$STAGE" -czf "$DIST/$P.tar.gz" "$P"
echo "make-release: $DIST/$P.tar.gz"

(cd "$DIST" && sha256sum "$(basename "$DEB")" "$P.tar.gz" > SHA256SUMS-linux.txt)
chmod 644 "$DEB" "$DIST/$P.tar.gz" "$DIST/SHA256SUMS-linux.txt"
echo "make-release: $DIST/SHA256SUMS-linux.txt"
