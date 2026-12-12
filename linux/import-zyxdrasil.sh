#!/bin/bash
# import-zyxdrasil.sh: copies Zyxdrasil into this framework, as the release will ship it.
#
#   linux/import-zyxdrasil.sh <your zyxdrasil checkout> [destination]
#
# - copies the checkout's last commit (HEAD): only files git tracks, never local leftovers.
#   Uncommitted changes are not copied (it says so); commit them first if you want them.
# - leaves out what linux/zyxdrasil-ignore.txt lists: the norns' installer and every prebuilt
#   program (the framework builds the helpers from their Go source: linux/build-zyxdrasil.sh)
# - replaces the destination (zyxdrasil/ in this repository) as a whole, and writes
#   <destination>/.source: the commit it came from
# - stops if a prebuilt program (an ELF file) would still be copied: then the ignore list
#   needs that file
#
# Then: linux/build.sh (or linux/make-release.sh), and commit zyxdrasil/.

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
IGNORE="$REPO/linux/zyxdrasil-ignore.txt"

fail() {
    echo "import-zyxdrasil: $*"
    exit 1
}

[ $# -ge 1 ] && [ $# -le 2 ] || fail "usage: $0 <your zyxdrasil checkout> [destination]"
SRC="$(cd "$1" 2>/dev/null && pwd)" || fail "no folder $1"
DEST="${2:-$REPO/zyxdrasil}"
git -C "$SRC" rev-parse --verify -q HEAD >/dev/null || fail "$SRC is not a git checkout with a commit"
[ "$(git -C "$SRC" rev-parse --show-toplevel)" = "$SRC" ] || fail "$SRC is not the root of its repository"
git -C "$SRC" cat-file -e HEAD:zyxdrasil.lua 2>/dev/null || fail "$SRC has no zyxdrasil.lua: not Zyxdrasil?"
[ -f "$IGNORE" ] || fail "no $IGNORE"

COMMIT="$(git -C "$SRC" rev-parse HEAD)"
if [ -n "$(git -C "$SRC" status --porcelain --untracked-files=no)" ]; then
    echo "import-zyxdrasil: note: $SRC has uncommitted changes; they are not copied (HEAD is)"
fi

# the ignore list as git pathspecs: ":(exclude,glob)<path>"
SPECS=(.)
while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed 's/[[:space:]]*$//; s/^[[:space:]]*//')"
    [ -n "$line" ] && SPECS+=(":(exclude,glob)$line")
done < "$IGNORE"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
git -C "$SRC" archive --format=tar HEAD -- "${SPECS[@]}" | tar -x -C "$TMP"

# no prebuilt program may come along: the framework builds everything it runs
ELF="$(find "$TMP" -type f -exec sh -c 'head -c 4 "$1" | od -An -tx1 | tr -d " \n" | grep -qx 7f454c46 && echo "${1#$2/}"' _ {} "$TMP" \;)"
[ -z "$ELF" ] || fail "prebuilt programs would be copied (add them to linux/zyxdrasil-ignore.txt):
$ELF"

cat > "$TMP/.source" <<EOF
# what linux/import-zyxdrasil.sh copied here: Zyxdrasil at this commit, without the files
# linux/zyxdrasil-ignore.txt lists. Don't edit these files here: change Zyxdrasil, then import.
commit $COMMIT
date $(git -C "$SRC" log -1 --format=%cI HEAD)
subject $(git -C "$SRC" log -1 --format=%s HEAD)
EOF

rm -rf "$DEST.new"
mkdir -p "$(dirname "$DEST")"
cp -a "$TMP" "$DEST.new"
chmod 755 "$DEST.new"
rm -rf "$DEST"
mv "$DEST.new" "$DEST"
echo "import-zyxdrasil: $DEST is Zyxdrasil ${COMMIT:0:7} ($(find "$DEST" -type f | wc -l) files)"
