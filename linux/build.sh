#!/bin/bash
# build.sh: build Zyxdrasil for linux: norns, the plugin bridge (waf; configure when
# needed), the plugin (VST3, CLAP, LV2; DPF's make), and the Zyxdrasil script with its
# programs (linux/build-zyxdrasil.sh, into build/zyxdrasil). see readme-linux.md.
#
# usage: linux/build.sh [configure]   (configure: configure again first)

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
WAF="$REPO/deps/linux/bin/waf"
if [ ! -x "$WAF" ]; then
    echo "build.sh: no waf 2.1, run linux/setup-deps.sh first"
    exit 1
fi
cd "$REPO"
if [ "${1:-}" = "configure" ] || [ ! -f build/c4che/_cache.py ]; then
    python3 "$WAF" configure --desktop
fi
python3 "$WAF" -j "$(nproc)"
make -C linux/plugin -j "$(nproc)"
"$REPO/linux/build-zyxdrasil.sh"
echo "build.sh: done. run: linux/zyxdrasil.sh   plugin: linux/install.sh"
