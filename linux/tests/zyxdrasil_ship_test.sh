#!/bin/bash
# zyxdrasil_ship_test.sh: the way Zyxdrasil gets into the framework.
#   import: linux/import-zyxdrasil.sh copies the last commit only, leaves out what
#           linux/zyxdrasil-ignore.txt lists, refuses prebuilt programs, writes .source
#   oscnotify: the wrapper linux/build-zyxdrasil.sh makes turns the norns' /home/we into $HOME
# run from the repo root: bash linux/tests/zyxdrasil_ship_test.sh

set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fails=0
check() { # check <name> <command...>
    local name="$1"
    shift
    if ! "$@" >/dev/null 2>&1; then
        echo "FAIL $name"
        fails=$((fails + 1))
    fi
}

# --- a small Zyxdrasil repository ---
Z="$T/zyx"
mkdir -p "$Z/lib/aubiogo" "$Z/lib/oscnotify" "$Z/.idea" "$Z/lib/oilcan_presets"
cd "$Z"
git init -q .
git config user.email test@invalid
git config user.name test
echo 'print("zyxdrasil")' > zyxdrasil.lua
echo 'GPL' > LICENSE
echo 'x' > .gitignore
echo 'x' > .idea/workspace.xml
echo 'sudo apt' > lib/install.sh
echo 'local I={}' > lib/installer.lua
echo 'preset' > lib/oilcan_presets/a.json
echo 'package main' > lib/aubiogo/main.go
printf '#!/bin/bash\n./oscnotify\n' > lib/oscnotify/run.sh
chmod +x lib/oscnotify/run.sh
cp /bin/true lib/aubiogo/aubiogo        # a prebuilt program, on the ignore list
cp /bin/true lib/aubiogo/aubiogo.x86_64
cp /bin/true lib/cjson.so
git add -A
git commit -qm one
COMMIT="$(git rev-parse HEAD)"
echo 'changed' > lib/installer.lua        # uncommitted: not copied
echo 'new' > untracked.lua                 # untracked: not copied
cd "$REPO"

D="$T/out/zyxdrasil"
OUT="$(linux/import-zyxdrasil.sh "$Z" "$D" 2>&1)"
check "import runs" test -f "$D/zyxdrasil.lua"
check "says uncommitted changes stay behind" grep -q "uncommitted" <<<"$OUT"
check "copies the script" test -f "$D/lib/installer.lua"
check "copies data folders" test -f "$D/lib/oilcan_presets/a.json"
check "copies Go source" test -f "$D/lib/aubiogo/main.go"
check "copies the licence" test -f "$D/LICENSE"
check "keeps run.sh executable" test -x "$D/lib/oscnotify/run.sh"
check "the committed version, not the working copy" grep -qx 'local I={}' "$D/lib/installer.lua"
check "no untracked files" test ! -e "$D/untracked.lua"
check "no install.sh" test ! -e "$D/lib/install.sh"
check "no .gitignore" test ! -e "$D/.gitignore"
check "no .idea" test ! -e "$D/.idea"
check "no .git" test ! -e "$D/.git"
check "no prebuilt aubiogo" test ! -e "$D/lib/aubiogo/aubiogo"
check "no .x86_64 builds" test ! -e "$D/lib/aubiogo/aubiogo.x86_64"
check "no cjson.so" test ! -e "$D/lib/cjson.so"
check ".source names the commit" grep -qx "commit $COMMIT" "$D/.source"
check "no folder left over" test ! -e "$D.new"

# a prebuilt program the list doesn't know: refused, and the earlier import stays
cp /bin/true "$Z/lib/aubiogo/helper"
(cd "$Z" && git add -A && git commit -qm two)
check "a program not on the list is refused" bash -c "! linux/import-zyxdrasil.sh '$Z' '$D'"
check "the earlier import stays" grep -qx "commit $COMMIT" "$D/.source"
check "not a zyxdrasil checkout: refused" bash -c "! linux/import-zyxdrasil.sh '$T/out' '$T/x'"

# --- the oscnotify wrapper (as linux/build-zyxdrasil.sh writes it) ---
W="$T/w"
mkdir -p "$W"
sed -n "/^cat > \"\$NEW\/lib\/oscnotify\/oscnotify\" <<'EOF'$/,/^EOF$/p" linux/build-zyxdrasil.sh | sed '1d;$d' > "$W/oscnotify"
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' > "$W/oscnotify.bin"
chmod +x "$W/oscnotify" "$W/oscnotify.bin"
GOT="$(HOME=/h/zyxdrasil "$W/oscnotify" -path /home/we/dust/code/zyxdrasil/ -addr /oscpage /home/we /home/web/x 'a b')"
WANT="$(printf '%s\n' -path /h/zyxdrasil/dust/code/zyxdrasil/ -addr /oscpage /h/zyxdrasil /home/web/x 'a b')"
check "wrapper: /home/we becomes HOME, nothing else changes" test "$GOT" = "$WANT"
# dust/code/zyxdrasil is a link (linux/zyxdrasil.sh): oscnotify gets the folder it points to
H="$T/h"
mkdir -p "$H/dust/code" "$T/script"
ln -s "$T/script" "$H/dust/code/zyxdrasil"
GOT="$(HOME="$H" "$W/oscnotify" -path /home/we/dust/code/zyxdrasil/)"
WANT="$(printf '%s\n' -path "$(readlink -f "$T/script")")"
check "wrapper: a link becomes the folder it points to" test "$GOT" = "$WANT"

if [ $fails -eq 0 ]; then
    echo "zyxdrasil ship: all scenarios pass"
else
    echo "zyxdrasil ship: $fails failures"
    exit 1
fi
