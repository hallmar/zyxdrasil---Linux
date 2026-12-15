#!/bin/bash
# build-zyxdrasil.sh: makes Zyxdrasil ready to run, as its own lib/install.sh does on a norns:
# the copy in zyxdrasil/ (linux/import-zyxdrasil.sh) plus its programs, built here from their
# Go source instead of downloaded.
#
#   linux/build-zyxdrasil.sh [output]     (default: build/zyxdrasil)
#
# - copies zyxdrasil/ to the output; the copy in the repository is never changed
# - builds lib/<name>/<name> for aubiogo, acrostic, oscconnect, osccpu and oscnotify, where
#   Zyxdrasil looks for them on a norns (lib/installer.lua checks they exist; zyxdrasil.lua
#   and the run.sh files start them)
#     CGO_ENABLED=0: plain static programs; GOFLAGS=-mod=readonly: only the module versions
#     and checksums in each go.mod/go.sum; GOTOOLCHAIN=local: never downloads another Go;
#     GOAMD64=v1: runs on any 64-bit PC (as the rest of the package). The modules come from
#     the Go module proxy (or Go's cache), checked against go.sum.
# - oscnotify: lib/oscnotify/run.sh passes it the norns' paths (/home/we/dust/...), which
#   don't exist here, and it stops on a path that doesn't exist. it also stops on a link
#   (it doesn't follow one), and dust/code/zyxdrasil is one. so lib/oscnotify/oscnotify is a
#   small wrapper: /home/we becomes this home ($HOME, ~/zyxdrasil), a link the folder it
#   points to, and it starts the real program, lib/oscnotify/oscnotify.bin. (Other programs'
#   /home/we paths go through src/home_we, a library the launcher preloads; a Go program
#   built without cgo doesn't load it.)
# - replaces the output as a whole, at the end

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$REPO/zyxdrasil"
OUT="${1:-$REPO/build/zyxdrasil}"
HELPERS="aubiogo acrostic oscconnect osccpu oscnotify"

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

for h in $HELPERS; do
    [ -f "$NEW/lib/$h/go.mod" ] || fail "no lib/$h/go.mod in the copy"
    bin="lib/$h/$h"
    [ "$h" = oscnotify ] && bin="lib/oscnotify/oscnotify.bin"
    echo "build-zyxdrasil: $bin"
    (cd "$NEW/lib/$h" && go build -trimpath -ldflags "-s -w -buildid=" -o "$NEW/$bin" .)
    # a program for this computer, and built as asked
    head -c 4 "$NEW/$bin" | od -An -tx1 | tr -d ' \n' | grep -qx 7f454c46 || fail "$bin is not a program"
    go version -m "$NEW/$bin" | grep -q "CGO_ENABLED=0" || fail "$bin was built with cgo"
done

cat > "$NEW/lib/oscnotify/oscnotify" <<'EOF'
#!/bin/bash
# Zyxdrasil for Linux (linux/build-zyxdrasil.sh): run.sh gives the norns' paths
# (/home/we/...); here they are in this home ($HOME), and dust/code/zyxdrasil is a link,
# which oscnotify doesn't follow: it gets the folder. The program is oscnotify.bin.
args=()
for a in "$@"; do
    case "$a" in
        /home/we | /home/we/*)
            a="$HOME${a#/home/we}"
            [ -e "$a" ] && a="$(readlink -f "$a")"
            ;;
    esac
    args+=("$a")
done
exec "$(dirname "$0")/oscnotify.bin" "${args[@]}"
EOF
chmod 755 "$NEW/lib/oscnotify/oscnotify"

# what zyxdrasil.lua and the run.sh files run directly must be executable
for f in "$NEW"/lib/*/run.sh; do
    [ -x "$f" ] || fail "${f#$NEW/} is not executable (import it again after a chmod +x in Zyxdrasil)"
done

rm -rf "$OUT"
mv "$NEW" "$OUT"
echo "build-zyxdrasil: $OUT ready ($(sed -n 's/^commit //p' "$OUT/.source" | cut -c1-7))"
