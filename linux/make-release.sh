#!/bin/bash
# make-release.sh: the Skuld release files, in dist/:
#   skuld_<arch>.deb                     the installer (Linux Mint 22 / Ubuntu 24.04): norns,
#                                        maiden, the plugins, a menu entry; apt installs what
#                                        it needs (SuperCollider, PipeWire's jack library, ...)
#   Skuld-linux-<machine>-plugins.tar.gz the plugins on their own (VST3, CLAP, LV2)
#   SHA256SUMS-linux.txt                 checksums of both
# the names carry no version (it is in the package and in linux/VERSION), so the newest
# release's files are always at github.com/<owner>/<repo>/releases/latest/download/<name>
#
# needs what linux/setup-deps.sh --maiden provides. the version is linux/VERSION.
# see readme-linux.md.
#
# usage: linux/make-release.sh [--no-maiden] [--no-build]
#   --no-maiden  a package without maiden (the web editor and script catalog)
#   --no-build   package the build as it is (it must have been configured by this
#                checkout's wscript, which keeps build paths out of the binaries)

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NORNS_HOME="${NORNS_HOME:-$HOME/norns}"
VERSION="$(tr -d ' \n' < "$REPO/linux/VERSION")"
ARCH="$(dpkg --print-architecture)"
MACHINE="$(uname -m)"
DIST="$REPO/dist"
OUT="$REPO/build/release"
SRC="$REPO/deps/linux/src"

WITH_MAIDEN=1
BUILD=1
for a in "$@"; do
    case "$a" in
    --no-maiden) WITH_MAIDEN=0 ;;
    --no-build) BUILD=0 ;;
    *) echo "usage: $0 [--no-maiden] [--no-build]"; exit 1 ;;
    esac
done

fail() {
    echo "make-release: $*"
    exit 1
}

# every file of the release carries this time (reproducible archives)
export SOURCE_DATE_EPOCH="$(git -C "$REPO" log -1 --format=%ct 2>/dev/null || date +%s)"

MAIDEN="$NORNS_HOME/maiden"
if [ $WITH_MAIDEN -eq 1 ] && [ ! -x "$MAIDEN/maiden" ]; then
    fail "no maiden in $MAIDEN: run linux/setup-deps.sh --maiden (or --no-maiden)"
fi

echo "== Skuld $VERSION ($ARCH)"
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
fi
for f in build/norns/norns build/ws-wrapper/ws-wrapper build/linux/plugin_bridge \
    build/plugin/Skuld.clap build/plugin/Skuld.vst3 build/plugin/Skuld.lv2/manifest.ttl; do
    [ -e "$f" ] || fail "no $f (build first, or leave out --no-build)"
done

rm -rf "$OUT"
mkdir -p "$OUT" "$DIST"

# --- the package tree -------------------------------------------------------------------
ROOT="$OUT/deb"
OPT="$ROOT/opt/skuld"
T="$OPT/norns" # same layout as the checkout: norns.sh finds everything where it expects
mkdir -p "$T/build/norns" "$T/build/ws-wrapper" "$T/build/linux" "$T/linux" "$T/update" "$OPT/lib" "$OPT/bin"

for f in lua sc resources doc matronrc.lua LICENSE.txt readme-linux.md; do
    cp -R "$REPO/$f" "$T/"
done
cp "$REPO/update/version.txt" "$T/update/"
cp "$REPO/linux/norns.sh" "$REPO/linux/VERSION" "$REPO/linux/first-start-scripts" "$T/linux/"
# norns.sh: libmonome in /opt/skuld/lib, maiden in /opt/skuld/maiden
echo deb > "$T/linux/packaged"

install -m 755 build/norns/norns "$T/build/norns/"
install -m 755 build/ws-wrapper/ws-wrapper "$T/build/ws-wrapper/"
install -m 755 build/linux/plugin_bridge "$T/build/linux/"

# libmonome: not packaged by Ubuntu, so it comes along (the one norns was linked with)
MONOME="$(ldd build/norns/norns | awk '$1 == "libmonome.so.1" { print $3 }')"
[ -n "$MONOME" ] && [ -f "$MONOME" ] || fail "libmonome.so.1 not found (linux/setup-deps.sh installs it)"
install -m 644 "$(readlink -f "$MONOME")" "$OPT/lib/libmonome.so.1"

# audiowaveform: scripts (zyxdrasil) draw waveforms with it, and Ubuntu has no package of it.
# the build linux/setup-deps.sh installs (BBC's Debian 13 .deb, the libraries of Ubuntu
# 24.04). in /opt/skuld/bin, not /usr/bin, so it never clashes with an audiowaveform package
AW="$(command -v audiowaveform || true)"
[ -n "$AW" ] || fail "no audiowaveform (linux/setup-deps.sh installs it)"
install -m 755 "$AW" "$OPT/bin/audiowaveform"
AW_VERSION="$("$AW" --version 2>&1 | grep -o '[0-9][0-9.]*' | head -1)"

if [ $WITH_MAIDEN -eq 1 ]; then
    mkdir -p "$OPT/maiden"
    cp -R "$MAIDEN/." "$OPT/maiden/"
    rm -f "$OPT/maiden/"*.log
    # the web app's source maps: not needed to run it, and they carry build paths
    find "$OPT/maiden" -name '*.map' -delete
fi

# the plugins where DAWs look for them on every Linux system
mkdir -p "$ROOT/usr/lib/vst3" "$ROOT/usr/lib/clap" "$ROOT/usr/lib/lv2"
cp -R build/plugin/Skuld.vst3 "$ROOT/usr/lib/vst3/"
install -m 755 build/plugin/Skuld.clap "$ROOT/usr/lib/clap/"
cp -R build/plugin/Skuld.lv2 "$ROOT/usr/lib/lv2/"

# the command and the menu entry
mkdir -p "$ROOT/usr/bin" "$ROOT/usr/share/applications" "$ROOT/usr/share/icons/hicolor/256x256/apps"
cat > "$ROOT/usr/bin/skuld" <<'EOF'
#!/bin/sh
# Skuld (norns on linux): the norns home is ~/norns (NORNS_HOME); skuld --terminal for the REPL
exec /opt/skuld/norns/linux/norns.sh "$@"
EOF
chmod 755 "$ROOT/usr/bin/skuld"
cat > "$ROOT/usr/share/applications/skuld.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Skuld
GenericName=norns
Comment=norns sound computer: scripts, engines, maiden
Exec=skuld
Icon=skuld
Terminal=false
Categories=AudioVideo;Audio;Music;
EOF
install -m 644 "$REPO/linux/skuld-icon.png" "$ROOT/usr/share/icons/hicolor/256x256/apps/skuld.png"

# release binaries without symbols (and the debug info's paths)
find "$ROOT" -type f | while read -r f; do
    if [ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' ')" = 7f454c46 ]; then
        case "$f" in
        *.so | *.so.* | *.clap) strip --strip-unneeded "$f" ;;
        *) strip "$f" ;;
        esac
    fi
done

# no build paths (with the user name in them) in what goes out
LEAKS="$(grep -rlaF -e "$REPO" -e "$HOME/" "$ROOT" || true)"
[ -z "$LEAKS" ] || fail "build paths in: $LEAKS"

# --- licenses ---------------------------------------------------------------------------
DOC="$ROOT/usr/share/doc/skuld"
mkdir -p "$DOC/licenses"
cp "$REPO/LICENSE.txt" "$DOC/licenses/norns-GPL-3.0.txt"
cp "$REPO/third-party/DPF/LICENSE" "$DOC/licenses/DPF-ISC.txt"
eval "$(grep -E '^(LIBMONOME_COMMIT|BLOCKLY_VERSION|FENGARI_WEB_VERSION)=' "$REPO/linux/setup-deps.sh")"
if [ -f "$SRC/libmonome/COPYRIGHT" ]; then
    cp "$SRC/libmonome/COPYRIGHT" "$DOC/licenses/libmonome-ISC.txt"
else
    curl -sSfL -o "$DOC/licenses/libmonome-ISC.txt" \
        "https://raw.githubusercontent.com/monome/libmonome/$LIBMONOME_COMMIT/COPYRIGHT"
fi
if [ $WITH_MAIDEN -eq 1 ]; then
    for l in "maiden/LICENSE:maiden-GPL-3.0.txt" "blockly-$BLOCKLY_VERSION/LICENSE:blockly-Apache-2.0.txt" \
        "fengari-web-$FENGARI_WEB_VERSION/LICENSE:fengari-web-MIT.txt"; do
        [ -f "$SRC/${l%%:*}" ] || fail "no $SRC/${l%%:*} (linux/setup-deps.sh --maiden puts it there)"
        cp "$SRC/${l%%:*}" "$DOC/licenses/${l#*:}"
    done
fi
cat > "$DOC/copyright" <<EOF
Skuld $VERSION: norns on Linux, an unofficial community port, not affiliated with monome.
Source: the Skuld repository (a fork of Verdandi, which is based on monome's norns).

norns (/opt/skuld/norns, the plugin bridge): GPL-3.0, monome and contributors
  licenses/norns-GPL-3.0.txt
the plugin (/usr/lib/vst3, clap, lv2): GPL-3.0-or-later, built with DPF (ISC, Filipe Coelho)
  licenses/DPF-ISC.txt
libmonome (/opt/skuld/lib): ISC, William Light and contributors, commit $LIBMONOME_COMMIT
  licenses/libmonome-ISC.txt
EOF
if [ $WITH_MAIDEN -eq 1 ]; then
    cat >> "$DOC/copyright" <<EOF
maiden (/opt/skuld/maiden): GPL-3.0, monome and contributors; its web app bundles
  JavaScript packages under their own (permissive) licenses
  licenses/maiden-GPL-3.0.txt
blockly $BLOCKLY_VERSION (the script builder): Apache-2.0, Google
  licenses/blockly-Apache-2.0.txt
fengari-web $FENGARI_WEB_VERSION (the script builder): MIT, Benoit Giannangeli, Daurnimator
  licenses/fengari-web-MIT.txt
EOF
fi
cat >> "$DOC/copyright" <<EOF
audiowaveform $AW_VERSION (/opt/skuld/bin): GPL-3.0, BBC, https://github.com/bbc/audiowaveform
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
    ! -path "$OPT/maiden/*" -exec sh -c 'head -c 4 "$1" | grep -q ELF && echo "$1"' _ {} \;)
# the programs norns.sh starts: sclang and scsynth with sc3-plugins (the engines use them),
# jack_lsp / jack_connect (jackd2, also the jack server without PipeWire), PipeWire's jack
# library (the sound card shared with the desktop), pgrep / pkill (procps)
for p in supercollider-language supercollider-server sc3-plugins-server sc3-plugins-language \
    jackd2 pipewire-jack procps; do
    add_dep "$p"
done
DEPENDS="$(IFS=,; echo "${DEPS[*]}" | sed 's/,/, /g')"

mkdir -p "$ROOT/DEBIAN"
cat > "$ROOT/DEBIAN/control" <<EOF
Package: skuld
Version: $VERSION
Architecture: $ARCH
Maintainer: Skuld contributors <noreply@skuld.invalid>
Installed-Size: $(du -sk --exclude=DEBIAN "$ROOT" | cut -f1)
Depends: $DEPENDS, aubio-tools, sox
Recommends: xdg-utils
Suggests: golang-go
Section: sound
Priority: optional
Homepage: https://monome.org/docs/norns/
Description: norns on Linux, with a VST3 / CLAP / LV2 plugin
 Skuld runs norns, the sound computer by monome, on a Linux computer: the same
 scripts, engines, softcut and maiden, in a window that is the norns device,
 with a virtual grid, arc, MIDI keyboard and crow. On its first start it
 installs the tracker zyxdrasil from GitHub. The plugin (VST3, CLAP, LV2) puts
 norns into a DAW track. An unofficial community port, not affiliated with
 monome. Start it from the menu or with: skuld
EOF

DEB="$DIST/skuld_${ARCH}.deb"
# 755 / 644, whatever the umask
chmod -R u+rwX,go+rX,go-w "$ROOT"
find "$ROOT" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$DEB" >/dev/null
echo "make-release: $DEB"

# --- the plugins on their own -----------------------------------------------------------
P="Skuld-linux-$MACHINE-plugins"
mkdir -p "$OUT/$P"
cp -R "$ROOT/usr/lib/vst3/Skuld.vst3" "$ROOT/usr/lib/clap/Skuld.clap" "$ROOT/usr/lib/lv2/Skuld.lv2" "$OUT/$P/"
cp "$REPO/LICENSE.txt" "$OUT/$P/LICENSE.txt"
cp "$REPO/third-party/DPF/LICENSE" "$OUT/$P/LICENSE-DPF.txt"
cat > "$OUT/$P/README.txt" <<EOF
Skuld $VERSION plugins: norns in a DAW track (Linux, $MACHINE)

Skuld.vst3, Skuld.clap and Skuld.lv2 are the same plugin: a stereo effect with MIDI
input. The track's audio and MIDI go into norns, and norns' sound comes back into the
track. The plugin needs Skuld itself running on this computer (the .deb from the same
release, or a build: readme-linux.md); without it the plugin passes the audio through.

Install (just for you):
  mkdir -p ~/.vst3 ~/.clap ~/.lv2
  cp -r Skuld.vst3 ~/.vst3/
  cp Skuld.clap ~/.clap/
  cp -r Skuld.lv2 ~/.lv2/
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
