#!/bin/bash
# install.sh: the Zyxdrasil plugin where linux DAWs look for plugins of this user (~/.vst3,
# ~/.clap, ~/.lv2), and Zyxdrasil in the applications menu (it runs linux/zyxdrasil.sh).
#
# usage: linux/install.sh [--link] [--no-launcher]
#   --link: link the plugins to build/plugin instead of copying (a rebuild updates them)
#   --uninstall: remove what this put there

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
B="$REPO/build/plugin"
LINK=0
LAUNCHER=1
UNINSTALL=0
for a in "$@"; do
    case "$a" in
    --link) LINK=1 ;;
    --no-launcher) LAUNCHER=0 ;;
    --uninstall) UNINSTALL=1 ;;
    *) echo "usage: $0 [--link] [--no-launcher] [--uninstall]"; exit 1 ;;
    esac
done

APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP="$APPS/zyxdrasil.desktop"
PLUGINS=("$HOME/.vst3/Zyxdrasil.vst3" "$HOME/.clap/Zyxdrasil.clap" "$HOME/.lv2/Zyxdrasil.lv2")

if [ $UNINSTALL -eq 1 ]; then
    for p in "${PLUGINS[@]}" "$DESKTOP"; do
        [ -e "$p" ] || [ -L "$p" ] && rm -rf "$p" && echo "removed $p"
    done
    exit 0
fi

for f in Zyxdrasil.vst3 Zyxdrasil.clap Zyxdrasil.lv2/manifest.ttl; do
    if [ ! -e "$B/$f" ]; then
        echo "install.sh: no $B/$f, run linux/build.sh first"
        exit 1
    fi
done

put() { # <built> <destination>
    mkdir -p "$(dirname "$2")"
    rm -rf "$2"
    if [ $LINK -eq 1 ]; then
        ln -s "$1" "$2"
    else
        cp -R "$1" "$2"
    fi
    echo "plugin: $2"
}
put "$B/Zyxdrasil.vst3" "${PLUGINS[0]}"
put "$B/Zyxdrasil.clap" "${PLUGINS[1]}"
put "$B/Zyxdrasil.lv2" "${PLUGINS[2]}"

if [ $LAUNCHER -eq 1 ]; then
    mkdir -p "$APPS"
    cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Zyxdrasil
GenericName=norns
Comment=norns scripts, engines and softcut on this computer
Exec="$REPO/linux/zyxdrasil.sh"
Icon=$REPO/linux/zyxdrasil-icon.png
Terminal=false
Categories=AudioVideo;Audio;Music;
EOF
    echo "launcher: $DESKTOP"
fi
echo "install.sh: done. start Zyxdrasil, then put the Zyxdrasil plugin on a track in the DAW."
