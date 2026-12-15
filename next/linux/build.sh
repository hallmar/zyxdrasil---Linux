#!/bin/bash
# next/linux/build.sh: builds Zyxdrasil for Linux on upstream norns (the rebuild; it grows
# in next/ next to the current tree, and builds into build-new/).
#
#   1. build-new/norns: a copy of third-party/norns (monome/norns v3.0.2, a submodule that
#      is never changed), with next/patches/norns applied in order, the stand-ins of
#      next/src/standins put in, and our own Lua (next/lua) added
#   2. waf (deps/linux/bin/waf) with next/wscript: build-new/waf/next/norns and the /home/we
#      library
#   3. the Zyxdrasil script and its programs: linux/build-zyxdrasil.sh build-new/zyxdrasil
#
# usage: next/linux/build.sh [configure]   (configure: configure again first)

set -eu
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
UPSTREAM="$REPO/third-party/norns"
OUT="$REPO/build-new"
WAF="$REPO/deps/linux/bin/waf"
# waf's lock file (it keeps the build's whole environment) only in build-new/waf, never in
# the source tree; and named apart from the current tree's build
export WAFLOCK=.lock-waf-next NO_LOCK_IN_RUN=1 NO_LOCK_IN_TOP=1

fail() {
    echo "build: $*" >&2
    exit 1
}

[ -x "$WAF" ] || fail "no waf 2.1: run linux/setup-deps.sh first"
[ -f "$UPSTREAM/matron/src/main.cc" ] || fail "no third-party/norns: git submodule update --init third-party/norns"
[ -f "$UPSTREAM/crone/softcut/softcut-lib/src/Voice.cpp" ] && [ -f "$UPSTREAM/third-party/link/include/ableton/Link.hpp" ] ||
    fail "norns' own submodules are missing: git -C third-party/norns submodule update --init --recursive"

# 1. the copy of norns, made new each time in a folder of its own, then put in place
mkdir -p "$OUT"
STAGE="$OUT/norns.new"
rm -rf "$STAGE"
mkdir -p "$STAGE"
for d in matron crone lua sc norns resources; do
    rsync -a --exclude=.git "$UPSTREAM/$d" "$STAGE/"
done
mkdir -p "$STAGE/update"
cp "$UPSTREAM/update/version.txt" "$STAGE/update/"
for p in "$REPO"/next/patches/norns/*.patch; do
    patch -d "$STAGE" -p1 --forward --batch --quiet --no-backup-if-mismatch < "$p" ||
        fail "$(basename "$p") does not apply to third-party/norns"
done
# the Pi's OLED chip header, which needs ARM and GPIO headers: the stand-in's
cp "$REPO/next/src/standins/ssd1322.h" "$STAGE/matron/src/hardware/screen/ssd1322.h"
# our own Lua (next/lua), next to norns'. a change to a norns file is a patch, never a copy
(cd "$REPO/next" && find lua -type f -name '*.lua') | while read -r f; do
    [ ! -e "$STAGE/$f" ] || fail "next/$f would replace norns' own file: change it with a patch"
    mkdir -p "$(dirname "$STAGE/$f")"
    cp "$REPO/next/$f" "$STAGE/$f"
done
rm -rf "$OUT/norns"
mv "$STAGE" "$OUT/norns"

# 2. norns and the /home/we library
cd "$REPO/next"
if [ "${1:-}" = "configure" ] || [ ! -f "$OUT/waf/c4che/_cache.py" ]; then
    python3 "$WAF" configure --out="$OUT/waf"
fi
# from the folder that has the lock file
(cd "$OUT/waf" && python3 "$WAF" build -j "$(nproc)") || fail "waf build failed"

# 3. the script
"$REPO/linux/build-zyxdrasil.sh" "$OUT/zyxdrasil"

echo "build: done. run: next/linux/zyxdrasil.sh"
