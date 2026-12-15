#!/bin/bash
# build-zyxdrasil.sh: makes Zyxdrasil ready to run, as its own lib/install.sh does on a norns:
# the copy in zyxdrasil/ (linux/import-zyxdrasil.sh) plus its programs, built here from their
# Go source instead of downloaded.
#
#   linux/build-zyxdrasil.sh [output]     (default: build/zyxdrasil)
#
# - copies zyxdrasil/ to the output; the copy in the repository is never changed
# - builds lib/<name>/<name> for every program the copy has the Go source of (a folder
#   lib/<name>/ with a go.mod; now aubiogo, oscconnect and osccpu), where Zyxdrasil looks for
#   them on a norns (zyxdrasil.lua, sample.lua and the run.sh files start them). a program
#   Zyxdrasil adds or drops needs no change here
#     CGO_ENABLED=0: plain static programs; GOFLAGS=-mod=readonly: only the module versions
#     and checksums in each go.mod/go.sum; GOTOOLCHAIN=local: never downloads another Go;
#     GOAMD64=v1: runs on any 64-bit PC (as the rest of the package). The modules come from
#     the Go module proxy (or Go's cache), checked against go.sum.
# - stops if lib/installer.lua checks for a program (lib/<name>/<name>) the copy has no
#   source for: Zyxdrasil would say "INSTALL NEEDED"
# - replaces the output as a whole, at the end

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$REPO/zyxdrasil"
OUT="${1:-$REPO/build/zyxdrasil}"

fail() {
    echo "build-zyxdrasil: $*"
    exit 1
}

[ -f "$SRC/zyxdrasil.lua" ] || fail "no $SRC/zyxdrasil.lua: run linux/import-zyxdrasil.sh <your zyxdrasil checkout> first"
command -v go >/dev/null || fail "no go (golang-go): run linux/setup-deps.sh"

export CGO_ENABLED=0 GOFLAGS=-mod=readonly GOTOOLCHAIN=local
case "$(go env GOARCH)" in
    amd64) export GOAMD64=v1 ;;
    arm64) export GOARM64=v8.0 ;;
esac

NEW="$OUT.new"
rm -rf "$NEW"
mkdir -p "$(dirname "$OUT")"
cp -a "$SRC" "$NEW"

# the programs: every lib/<name>/ with a go.mod
HELPERS=""
for d in "$NEW"/lib/*/; do
    if [ -f "$d/go.mod" ]; then
        h="$(basename "$d")"
        HELPERS="$HELPERS $h"
    fi
done
[ -n "$HELPERS" ] || fail "no Go program in the copy's lib/"

for h in $HELPERS; do
    bin="lib/$h/$h"
    echo "build-zyxdrasil: $bin"
    (cd "$NEW/lib/$h" && go build -trimpath -ldflags "-s -w -buildid=" -o "$NEW/$bin" .)
    # a program for this computer, and built as asked
    head -c 4 "$NEW/$bin" | od -An -tx1 | tr -d ' \n' | grep -qx 7f454c46 || fail "$bin is not a program"
    go version -m "$NEW/$bin" | grep -q "CGO_ENABLED=0" || fail "$bin was built with cgo"
done

# every program Zyxdrasil's installer checks for (util.file_exists(... "lib/<name>/<name>"))
for bin in $(grep -o 'zyxdrasil/lib/[A-Za-z0-9_-]*/[A-Za-z0-9_-]*"' "$NEW/lib/installer.lua" 2>/dev/null | sed 's|^zyxdrasil/||; s|"$||'); do
    [ -x "$NEW/$bin" ] || fail "Zyxdrasil's installer checks for $bin, and the copy has no Go source for it"
done

# what zyxdrasil.lua and the run.sh files run directly must be executable
for f in "$NEW"/lib/*/run.sh; do
    [ -x "$f" ] || fail "${f#$NEW/} is not executable (import it again after a chmod +x in Zyxdrasil)"
done

rm -rf "$OUT"
mv "$NEW" "$OUT"
echo "build-zyxdrasil: $OUT ready ($(sed -n 's/^commit //p' "$OUT/.source" | cut -c1-7))"
