#!/bin/bash
# /home/we for Zyxdrasil (next/src/home_we): programs started with the library see
# Zyxdrasil's home at /home/we, and nothing else changes. run by next/tests/run.sh:
#   next/tests/home_we_test.sh <libzyxdrasil-home-we.so>

set -u
LIB="$1"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
H="$T/zyxdrasil home"   # a space in it, as a user's folder can have
mkdir -p "$H/dust/data"
echo hello > "$H/dust/data/a.txt"

fails=0
check() { # name, got, want
    if [ "$2" != "$3" ]; then
        echo "FAIL $1: got \"$2\", want \"$3\""
        fails=$((fails + 1))
    fi
}
we() { ZYXDRASIL_HOME_WE="$H" LD_PRELOAD="$LIB" "$@"; }

check "cat" "$(we cat /home/we/dust/data/a.txt)" "hello"
check "ls" "$(we ls /home/we/dust/data)" "a.txt"
we cp /home/we/dust/data/a.txt /home/we/dust/data/b.txt
check "cp" "$(cat "$H/dust/data/b.txt")" "hello"
we mv /home/we/dust/data/b.txt /home/we/dust/data/c.txt
check "mv" "$(ls "$H/dust/data" | tr '\n' ' ')" "a.txt c.txt "
we rm /home/we/dust/data/c.txt
we mkdir /home/we/dust/new
check "mkdir" "$([ -d "$H/dust/new" ] && echo yes)" "yes"
check "the shell, cd and globs" "$(we sh -c 'cd /home/we/dust/data && echo /home/we/dust/data/*.txt "$(pwd -P)"')" \
    "/home/we/dust/data/a.txt $(cd "$H/dust/data" && pwd -P)"
check "test -f" "$(we sh -c 'test -f /home/we/dust/data/a.txt && echo yes')" "yes"
check "/home/we itself" "$(we ls -d /home/we/)" "/home/we/"
if command -v lua5.3 >/dev/null; then
    check "lua io and os.execute" \
        "$(we lua5.3 -e 'local f = io.open("/home/we/dust/data/l.txt", "w"); f:write("lua"); f:close()
                         for l in io.lines("/home/we/dust/data/l.txt") do io.write(l, " ") end
                         io.flush(); os.execute("cat /home/we/dust/data/a.txt")')" "lua hello"
fi
# a program at /home/we/... runs
printf '#!/bin/sh\necho ran\n' > "$H/run.sh"
chmod +x "$H/run.sh"
check "exec" "$(we sh -c /home/we/run.sh)" "ran"

# other paths are left alone
check "/home/wendy" "$(we cat /home/wendy/x 2>&1 | grep -c 'No such file')" "1"
check "/home/we2" "$(we ls /home/we2 2>&1 | grep -c 'No such file')" "1"
check "relative home/we" "$(cd "$T" && we cat home/we/dust/data/a.txt 2>&1 | grep -c 'No such file')" "1"
# without ZYXDRASIL_HOME_WE nothing is mapped
check "not set" "$(LD_PRELOAD="$LIB" cat /home/we/dust/data/a.txt 2>&1 | grep -c 'No such file')" "1"
# and nothing is made at /home/we
check "no /home/we" "$([ -e /home/we ] || echo none)" "none"

[ $fails -eq 0 ] && echo "home_we: ok" || echo "home_we: $fails failed"
exit $((fails != 0))
