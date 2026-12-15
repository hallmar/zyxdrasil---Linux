#!/bin/bash
# zyxdrasil_ship_test.sh: the way Zyxdrasil gets into the framework.
#   import: linux/import-zyxdrasil.sh copies the last commit only, leaves out what
#           linux/zyxdrasil-ignore.txt lists, refuses prebuilt programs, writes .source
#   build: linux/build-zyxdrasil.sh builds every program the copy has the Go source of, and
#          stops if Zyxdrasil's installer checks for one it can't build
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
mkdir -p "$Z/lib/aubiogo" "$Z/lib/osccpu" "$Z/.idea" "$Z/lib/oilcan_presets"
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
printf '#!/bin/bash\n./osccpu\n' > lib/osccpu/run.sh
chmod +x lib/osccpu/run.sh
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
check "keeps run.sh executable" test -x "$D/lib/osccpu/run.sh"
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

# --- the build: every Go program in the copy, whatever their names ---
# a checkout of this repository's layout in the scratch folder: the script, and a copy with
# two programs (no modules: nothing to download) and an installer that checks for one
if command -v go >/dev/null; then
    B="$T/repo"
    mkdir -p "$B/linux" "$B/zyxdrasil/lib/one" "$B/zyxdrasil/lib/two" "$B/zyxdrasil/lib/data"
    cp linux/build-zyxdrasil.sh "$B/linux/"
    echo 'print("zyxdrasil")' > "$B/zyxdrasil/zyxdrasil.lua"
    echo 'commit 0' > "$B/zyxdrasil/.source"
    for h in one two; do
        printf 'module example.invalid/%s\n\ngo 1.18\n' "$h" > "$B/zyxdrasil/lib/$h/go.mod"
        printf 'package main\n\nfunc main() {}\n' > "$B/zyxdrasil/lib/$h/main.go"
    done
    printf '#!/bin/bash\n./two\n' > "$B/zyxdrasil/lib/two/run.sh"
    chmod +x "$B/zyxdrasil/lib/two/run.sh"
    echo 'x' > "$B/zyxdrasil/lib/data/a.json"
    echo 'if not util.file_exists(_path.code.."zyxdrasil/lib/one/one") then end' > "$B/zyxdrasil/lib/installer.lua"
    check "build: runs" "$B/linux/build-zyxdrasil.sh" "$T/built"
    check "build: the first program" test -x "$T/built/lib/one/one"
    check "build: the second program" test -x "$T/built/lib/two/two"
    check "build: no program for a folder without go.mod" test ! -e "$T/built/lib/data/data"
    check "build: the copy in the repository unchanged" test ! -e "$B/zyxdrasil/lib/one/one"
    # the installer checks for a program the copy has no source for: refused, the build kept
    echo 'if not util.file_exists(_path.code.."zyxdrasil/lib/gone/gone") then end' >> "$B/zyxdrasil/lib/installer.lua"
    check "build: a program the installer wants and can't be built is refused" \
        bash -c "! '$B/linux/build-zyxdrasil.sh' '$T/built'"
    check "build: the earlier build stays" test -x "$T/built/lib/one/one"
else
    echo "skip  the build of Zyxdrasil's programs (no go)"
fi

if [ $fails -eq 0 ]; then
    echo "zyxdrasil ship: all scenarios pass"
else
    echo "zyxdrasil ship: $fails failures"
    exit 1
fi
