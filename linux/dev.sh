#!/bin/bash
# linux/dev.sh: build, test, then start Zyxdrasil, stopping at the first step that fails.
#
#   linux/dev.sh [--debug] [--terminal]
#     --debug     a debug build (linux/build.sh --debug: with the virtual grid and arc)
#     --terminal  start with norns' Lua prompt and log in this terminal

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"

build_args=()
run_args=()
for arg in "$@"; do
    case "$arg" in
    --debug) build_args+=(--debug) ;;
    --terminal) run_args+=(--terminal) ;;
    *) echo "usage: $0 [--debug] [--terminal]" >&2; exit 2 ;;
    esac
done

"$REPO/linux/build.sh" "${build_args[@]}"
"$REPO/linux/tests/run.sh"
exec "$REPO/linux/zyxdrasil.sh" "${run_args[@]}"
