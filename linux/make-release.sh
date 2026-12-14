#!/bin/bash
# make-release.sh: the Zyxdrasil release files, in dist/:
#   zyxdrasil_<arch>.deb                     the installer (Linux Mint 22 / Ubuntu 24.04): the
#                                        Zyxdrasil script, norns, the plugins, a menu entry;
#                                        apt installs what it needs (SuperCollider, ...)
#   Zyxdrasil-linux-<machine>-plugins.tar.gz the plugins on their own (VST3, CLAP, LV2)
#   SHA256SUMS-linux.txt                 checksums of both
# the names carry no version (it is in the package and in linux/VERSION), so the newest
# release's files are always at github.com/<owner>/<repo>/releases/latest/download/<name>
#
# needs what linux/setup-deps.sh provides. the version is linux/VERSION. see BUILDING.md.
#
# the Zyxdrasil script is the copy in zyxdrasil/ (linux/import-zyxdrasil.sh) with its programs
# (linux/build-zyxdrasil.sh): /opt/zyxdrasil/zyxdrasil, read-only. a new Zyxdrasil comes with
# a new package; the app never downloads anything.
#
# usage: linux/make-release.sh [--no-build]
#   --no-build   package the build as it is (it must have been configured by this
#                checkout's wscript, which keeps build paths out of the binaries)

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NORNS_HOME="${NORNS_HOME:-$HOME/zyxdrasil}"
VERSION="$(tr -d ' \n' < "$REPO/linux/VERSION")"
ARCH="$(dpkg --print-architecture)"
MACHINE="$(uname -m)"
DIST="$REPO/dist"
OUT="$REPO/build/release"
SRC="$REPO/deps/linux/src"

BUILD=1
for a in "$@"; do
    case "$a" in
    --no-build) BUILD=0 ;;
    *) echo "usage: $0 [--no-build]"; exit 1 ;;
    esac
done

fail() {
    echo "make-release: $*"
    exit 1
}

# every file of the release carries this time (reproducible archives)
export SOURCE_DATE_EPOCH="$(git -C "$REPO" log -1 --format=%ct 2>/dev/null || date +%s)"

echo "== Zyxdrasil $VERSION ($ARCH)"
cd "$REPO"
if [ $BUILD -eq 1 ]; then
    WAF="$REPO/deps/linux/bin/waf"
    [ -x "$WAF" ] || fail "no waf 2.1, run linux/setup-deps.sh first"
    # configured again: the release is built with this wscript's flags; waf rebuilds what
    # the new flags change. the plugin's objects (make does not see flags) are built anew
    python3 "$WAF" configure --desktop
    python3 "$WAF" -j "$(nproc)"
    rm -rf build/plugin
    make -C linux/plugin -j "$(nproc)"
    linux/build-zyxdrasil.sh
fi
for f in build/norns/norns build/linux/plugin_bridge build/linux/plugin_rack build/zyxdrasil/zyxdrasil.lua \
    build/plugin/Zyxdrasil.clap build/plugin/Zyxdrasil.vst3 build/plugin/Zyxdrasil.lv2/manifest.ttl; do
    [ -e "$f" ] || fail "no $f (build first, or leave out --no-build)"
done
# the script built from the copy in zyxdrasil/ as it is now
cmp -s zyxdrasil/.source build/zyxdrasil/.source ||
    fail "build/zyxdrasil is not from the Zyxdrasil in zyxdrasil/: run linux/build-zyxdrasil.sh"
ZYX_COMMIT="$(sed -n 's/^commit //p' zyxdrasil/.source)"

rm -rf "$OUT"
mkdir -p "$OUT" "$DIST"

# --- the package tree -------------------------------------------------------------------
ROOT="$OUT/deb"
OPT="$ROOT/opt/zyxdrasil"
T="$OPT/norns" # same layout as the checkout: zyxdrasil.sh finds everything where it expects
mkdir -p "$T/build/norns" "$T/build/linux" "$T/linux" "$T/update" "$OPT/lib" "$OPT/bin"

for f in lua sc resources doc matronrc.lua LICENSE.txt; do
    cp -R "$REPO/$f" "$T/"
done
cp "$REPO/update/version.txt" "$T/update/"
cp "$REPO/linux/zyxdrasil.sh" "$REPO/linux/VERSION" "$T/linux/"
# zyxdrasil.sh: the script in /opt/zyxdrasil/zyxdrasil, libmonome in /opt/zyxdrasil/lib
echo deb > "$T/linux/packaged"

install -m 755 build/norns/norns "$T/build/norns/"
install -m 755 build/linux/plugin_bridge "$T/build/linux/"
install -m 755 build/linux/plugin_rack "$T/build/linux/"

# libmonome: not packaged by Ubuntu, so it comes along (the one norns was linked with)
MONOME="$(ldd build/norns/norns | awk '$1 == "libmonome.so.1" { print $3 }')"
[ -n "$MONOME" ] && [ -f "$MONOME" ] || fail "libmonome.so.1 not found (linux/setup-deps.sh installs it)"
install -m 644 "$(readlink -f "$MONOME")" "$OPT/lib/libmonome.so.1"

# audiowaveform: scripts (zyxdrasil) draw waveforms with it, and Ubuntu has no package of it.
# the build linux/setup-deps.sh installs (BBC's Debian 13 .deb, the libraries of Ubuntu
# 24.04). in /opt/zyxdrasil/bin, not /usr/bin, so it never clashes with an audiowaveform package
AW="$(command -v audiowaveform || true)"
[ -n "$AW" ] || fail "no audiowaveform (linux/setup-deps.sh installs it)"
install -m 755 "$AW" "$OPT/bin/audiowaveform"
AW_VERSION="$("$AW" --version 2>&1 | grep -o '[0-9][0-9.]*' | head -1)"

# the Zyxdrasil script and its programs, as built (read-only for users: owned by root)
cp -R build/zyxdrasil "$OPT/zyxdrasil"
ZYX_PROGRAMS="$(find "$OPT/zyxdrasil" -type f -exec sh -c 'head -c 4 "$1" | od -An -tx1 | tr -d " \n" | grep -qx 7f454c46 && echo "$1"' _ {} \;)"
# as many as linux/build-zyxdrasil.sh builds (its HELPERS line; oscnotify counts once, as
# oscnotify.bin)
eval "$(grep -E '^HELPERS=' "$REPO/linux/build-zyxdrasil.sh")"
N_HELPERS="$(echo $HELPERS | wc -w)"
[ "$(echo "$ZYX_PROGRAMS" | wc -l)" -eq "$N_HELPERS" ] ||
    fail "expected Zyxdrasil's $N_HELPERS programs ($HELPERS), found: $ZYX_PROGRAMS"

# the plugins where DAWs look for them on every Linux system
mkdir -p "$ROOT/usr/lib/vst3" "$ROOT/usr/lib/clap" "$ROOT/usr/lib/lv2"
cp -R build/plugin/Zyxdrasil.vst3 "$ROOT/usr/lib/vst3/"
install -m 755 build/plugin/Zyxdrasil.clap "$ROOT/usr/lib/clap/"
cp -R build/plugin/Zyxdrasil.lv2 "$ROOT/usr/lib/lv2/"

# the command and the menu entry
mkdir -p "$ROOT/usr/bin" "$ROOT/usr/share/applications" "$ROOT/usr/share/icons/hicolor/256x256/apps"
cat > "$ROOT/usr/bin/zyxdrasil" <<'EOF'
#!/bin/sh
# Zyxdrasil on linux: its home is ~/zyxdrasil (NORNS_HOME); zyxdrasil --terminal for the REPL
exec /opt/zyxdrasil/norns/linux/zyxdrasil.sh "$@"
EOF
chmod 755 "$ROOT/usr/bin/zyxdrasil"
cat > "$ROOT/usr/share/applications/zyxdrasil.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Zyxdrasil
GenericName=Tracker
Comment=Zyxdrasil, the tracker, on its norns engine
Exec=zyxdrasil
Icon=zyxdrasil
Terminal=false
Categories=AudioVideo;Audio;Music;
EOF
install -m 644 "$REPO/linux/zyxdrasil-icon.png" "$ROOT/usr/share/icons/hicolor/256x256/apps/zyxdrasil.png"

# release binaries without symbols (and the debug info's paths). Zyxdrasil's Go programs are
# built without them already (build-zyxdrasil.sh), and stay as built
find "$ROOT" -type f ! -path "$OPT/zyxdrasil/*" | while read -r f; do
    if [ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' ')" = 7f454c46 ]; then
        case "$f" in
        *.so | *.so.* | *.clap) strip --strip-unneeded "$f" ;;
        *) strip "$f" ;;
        esac
    fi
done

# any 64-bit PC, however old (cheap thin clients): no AVX in the C/C++ binaries (nothing is
# built with -march), and Zyxdrasil's programs (Go, which picks AVX at run time) built for the
# baseline
if [ "$ARCH" = amd64 ]; then
    AVX="$(find "$ROOT" -type f ! -path "$OPT/zyxdrasil/*" | while read -r f; do
        if [ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' ')" = 7f454c46 ] &&
            objdump -d --no-show-raw-insn "$f" | grep -qE '%[yz]mm'; then
            echo "$f"
        fi
    done)"
    [ -z "$AVX" ] || fail "AVX instructions (not every x86-64 PC has them) in: $AVX"
    for f in $ZYX_PROGRAMS; do
        go version -m "$f" | grep -q 'GOAMD64=v1' || fail "$f not built for GOAMD64=v1"
    done
fi

# no build paths (with the user name in them) in what goes out
LEAKS="$(grep -rlaF -e "$REPO" -e "$HOME/" "$ROOT" || true)"
[ -z "$LEAKS" ] || fail "build paths in: $LEAKS"

# --- licenses ---------------------------------------------------------------------------
DOC="$ROOT/usr/share/doc/zyxdrasil"
mkdir -p "$DOC/licenses"
cp "$REPO/LICENSE.txt" "$DOC/licenses/norns-GPL-3.0.txt"
# how to use it (keys, the window, your files)
cp "$REPO/readme.md" "$DOC/README.md"
cp "$REPO/third-party/DPF/LICENSE" "$DOC/licenses/DPF-ISC.txt"
cp "$REPO/third-party/clap/LICENSE" "$DOC/licenses/CLAP-MIT.txt"
CLAP_COMMIT="$(git -C "$REPO/third-party/clap" rev-parse HEAD)"
eval "$(grep -E '^LIBMONOME_COMMIT=' "$REPO/linux/setup-deps.sh")"
if [ -f "$SRC/libmonome/COPYRIGHT" ]; then
    cp "$SRC/libmonome/COPYRIGHT" "$DOC/licenses/libmonome-ISC.txt"
else
    curl -sSfL -o "$DOC/licenses/libmonome-ISC.txt" \
        "https://raw.githubusercontent.com/monome/libmonome/$LIBMONOME_COMMIT/COPYRIGHT"
fi
cp "$REPO/zyxdrasil/LICENSE" "$DOC/licenses/zyxdrasil-GPL-3.0.txt"
# the Go modules in Zyxdrasil's programs (their versions as built in, go.sum checked them), and
# Go's own standard library
GO_LICENSES=""
# (Go's own LICENSE, or in Debian's and Ubuntu's Go, the package's copyright file)
GO_LICENSE="$(go env GOROOT)/LICENSE"
if [ ! -f "$GO_LICENSE" ]; then
    GO_PKG="$(dpkg -S "$(readlink -f "$(go env GOROOT)/bin/go")" 2>/dev/null | cut -d: -f1 | head -1)"
    GO_LICENSE="/usr/share/doc/$GO_PKG/copyright"
fi
[ -f "$GO_LICENSE" ] || fail "no license file of Go found"
cp "$GO_LICENSE" "$DOC/licenses/go-BSD-3-Clause.txt"
for m in $(for f in $ZYX_PROGRAMS; do go version -m "$f"; done |
    awk '$1 == "dep" { print $2 "@" $3 }' | sort -u); do
    dir="$(cd "$OUT" && GOFLAGS= go mod download -json "$m" | sed -n 's/^\t"Dir": "\(.*\)",$/\1/p')"
    [ -n "$dir" ] && [ -d "$dir" ] || fail "Go module $m: not found"
    lic="$(find "$dir" -maxdepth 1 -type f \( -iname 'LICENSE*' -o -iname 'LICENCE*' -o -iname 'COPYING*' \) | sort | head -1)"
    [ -n "$lic" ] || fail "Go module $m: no license file"
    name="go-$(echo "$m" | tr '/@' '__').txt"
    cp "$lic" "$DOC/licenses/$name"
    GO_LICENSES="$GO_LICENSES  $m: licenses/$name
"
done
cat > "$DOC/copyright" <<EOF
Zyxdrasil for Linux $VERSION: the framework that runs Zyxdrasil on Linux, built on monome's
norns. Not affiliated with monome.
Source: https://github.com/hallmar/zyxdrasil---Linux

norns (/opt/zyxdrasil/norns, the plugin bridge, the plugin host): GPL-3.0, monome and
contributors
  licenses/norns-GPL-3.0.txt
the plugin host (/opt/zyxdrasil/norns/build/linux/plugin_rack) is built with the CLAP SDK's
headers (MIT, Alexandre Bique and contributors, commit $CLAP_COMMIT)
  licenses/CLAP-MIT.txt
the plugin (/usr/lib/vst3, clap, lv2): GPL-3.0-or-later, built with DPF (ISC, Filipe Coelho)
  licenses/DPF-ISC.txt
libmonome (/opt/zyxdrasil/lib): ISC, William Light and contributors, commit $LIBMONOME_COMMIT
  licenses/libmonome-ISC.txt
EOF
cat >> "$DOC/copyright" <<EOF
Zyxdrasil (/opt/zyxdrasil/zyxdrasil), commit $ZYX_COMMIT: GPL-3.0, its authors
  licenses/zyxdrasil-GPL-3.0.txt
its programs ($(echo $HELPERS | sed 's/ /, /g')) are built from its Go source,
with Go (licenses/go-BSD-3-Clause.txt) and these Go modules:
$GO_LICENSES
EOF
cat >> "$DOC/copyright" <<EOF
audiowaveform $AW_VERSION (/opt/zyxdrasil/bin): GPL-3.0, BBC, https://github.com/bbc/audiowaveform
  (the build of its Debian package)
  licenses/audiowaveform-GPL-3.0.txt
EOF
# the same GPL-3.0 text as norns'
cp "$REPO/LICENSE.txt" "$DOC/licenses/audiowaveform-GPL-3.0.txt"
echo "SuperCollider, sc3-plugins and the libraries come from the distribution (apt)." >> "$DOC/copyright"

# --- dependencies: from what the binaries load ------------------------------------------
# soname -> the noble package that has it (a new library fails here: add it)
declare -A PKG_OF=(
    [libc.so.6]=libc6 [libm.so.6]=libc6 [libstdc++.so.6]=libstdc++6 [libgcc_s.so.1]=libgcc-s1
    [libSDL2-2.0.so.0]=libsdl2-2.0-0 [libjack.so.0]="libjack-jackd2-0 | libjack0"
    [libsndfile.so.1]=libsndfile1 [libasound.so.2]=libasound2t64 [libudev.so.1]=libudev1
    [libevdev.so.2]=libevdev2 [libcairo.so.2]=libcairo2 [libfreetype.so.6]=libfreetype6
    [liblua5.3.so.0]=liblua5.3-0 [liblo.so.7]=liblo7 [libnng.so.1]=libnng1
    [libdns_sd.so.1]=libavahi-compat-libdnssd1 [libsamplerate.so.0]=libsamplerate0
    [libmonome.so.1]=bundled [libdl.so.2]=libc6 [libpthread.so.0]=libc6
    # the plugin host: the plugin's own window
    [libX11.so.6]=libx11-6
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
        [ "$p" = bundled ] || add_dep "$p"
    done
done < <(find "$ROOT" -type f \( -perm -u+x -o -name '*.so*' -o -name '*.clap' \) \
    -exec sh -c 'head -c 4 "$1" | grep -q ELF && echo "$1"' _ {} \;)
# the programs zyxdrasil.sh starts: sclang and scsynth with sc3-plugins (the engines use them),
# jack_lsp / jack_connect (jackd2, also the jack server without PipeWire), PipeWire's jack
# library (the sound card shared with the desktop), pgrep / pkill (procps); the window's TERM
# look draws its text in DejaVu Sans Mono (fonts-dejavu-core); Zyxdrasil's own: aubioonset
# (aubio-tools, which brings the libavcodec / libavformat its installer checks for), sox
for p in supercollider-language supercollider-server sc3-plugins-server sc3-plugins-language \
    jackd2 pipewire-jack procps fonts-dejavu-core aubio-tools sox; do
    add_dep "$p"
done
DEPENDS="$(IFS=,; echo "${DEPS[*]}" | sed 's/,/, /g')"

mkdir -p "$ROOT/DEBIAN"
cat > "$ROOT/DEBIAN/control" <<EOF
Package: zyxdrasil
Version: $VERSION
Architecture: $ARCH
Maintainer: Zyxdrasil contributors <noreply@zyxdrasil.invalid>
Installed-Size: $(du -sk --exclude=DEBIAN "$ROOT" | cut -f1)
Depends: $DEPENDS
Recommends: xdg-utils
Section: sound
Priority: optional
Homepage: https://github.com/hallmar/zyxdrasil---Linux
Description: the Zyxdrasil tracker on Linux, with a VST3 / CLAP / LV2 plugin
 Zyxdrasil is a tracker for the norns sound computer. This package is the
 framework that runs it on a Linux computer: the norns engine (matron, crone,
 softcut, SuperCollider), in a window with the screen, keys and encoders, a
 virtual grid, arc, MIDI keyboard and crow. The Zyxdrasil script comes with
 the package (a new version of Zyxdrasil comes with a new package); the app
 never downloads anything. The plugin (VST3, CLAP, LV2) puts Zyxdrasil into
 a DAW track. Built on norns by monome; not affiliated with monome. Start it
 from the menu or with: zyxdrasil
EOF

DEB="$DIST/zyxdrasil_${ARCH}.deb"
# 755 / 644, whatever the umask
chmod -R u+rwX,go+rX,go-w "$ROOT"
find "$ROOT" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$DEB" >/dev/null
echo "make-release: $DEB"

# --- the plugins on their own -----------------------------------------------------------
P="Zyxdrasil-linux-$MACHINE-plugins"
mkdir -p "$OUT/$P"
cp -R "$ROOT/usr/lib/vst3/Zyxdrasil.vst3" "$ROOT/usr/lib/clap/Zyxdrasil.clap" "$ROOT/usr/lib/lv2/Zyxdrasil.lv2" "$OUT/$P/"
cp "$REPO/LICENSE.txt" "$OUT/$P/LICENSE.txt"
cp "$REPO/third-party/DPF/LICENSE" "$OUT/$P/LICENSE-DPF.txt"
cat > "$OUT/$P/README.txt" <<EOF
Zyxdrasil $VERSION plugins: norns in a DAW track (Linux, $MACHINE)

Zyxdrasil.vst3, Zyxdrasil.clap and Zyxdrasil.lv2 are the same plugin: a stereo effect with MIDI
input. The track's audio and MIDI go into norns, and norns' sound comes back into the
track. The plugin needs Zyxdrasil itself running on this computer (the .deb from the same
release, or a build from source: BUILDING.md in the repository); without it the plugin
passes the audio through.

Install (just for you):
  mkdir -p ~/.vst3 ~/.clap ~/.lv2
  cp -r Zyxdrasil.vst3 ~/.vst3/
  cp Zyxdrasil.clap ~/.clap/
  cp -r Zyxdrasil.lv2 ~/.lv2/
then let the DAW scan for plugins again. The .deb installs them for everyone already
(/usr/lib/vst3, /usr/lib/clap, /usr/lib/lv2): don't install both.

GPL-3.0-or-later (LICENSE.txt); built with DPF (ISC, LICENSE-DPF.txt).
EOF
chmod -R u+rwX,go+rX,go-w "$OUT/$P"
find "$OUT/$P" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$SOURCE_DATE_EPOCH" \
    -C "$OUT" -czf "$DIST/$P.tar.gz" "$P"
echo "make-release: $DIST/$P.tar.gz"

(cd "$DIST" && sha256sum "$(basename "$DEB")" "$P.tar.gz" > SHA256SUMS-linux.txt)
chmod 644 "$DEB" "$DIST/$P.tar.gz" "$DIST/SHA256SUMS-linux.txt"
echo "make-release: $DIST/SHA256SUMS-linux.txt"
