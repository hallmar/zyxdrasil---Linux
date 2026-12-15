#!/bin/bash
# linux/install.sh: a checkout's Zyxdrasil for you alone, without the package: the DAW
# plugin where DAWs look (~/.vst3, ~/.clap, ~/.lv2) and Zyxdrasil in the applications menu
# (it runs this checkout's linux/zyxdrasil.sh). Links, so a new build is picked up.
#
#   linux/install.sh [--uninstall]
#
# Don't use it beside the package: the DAW would find the plugin twice.

set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$REPO/build/daw-plugin"
MENU="${XDG_DATA_HOME:-$HOME/.local/share}/applications/zyxdrasil.desktop"
PUT=("$HOME/.vst3/Zyxdrasil.vst3" "$HOME/.clap/Zyxdrasil.clap" "$HOME/.lv2/Zyxdrasil.lv2")

case "${1:-}" in
    --uninstall)
        for f in "${PUT[@]}" "$MENU"; do
            if [ -L "$f" ] || [ -f "$f" ]; then
                rm -f "$f"
                echo "install: removed $f"
            fi
        done
        exit 0
        ;;
    "") ;;
    *)
        echo "usage: $0 [--uninstall]" >&2
        exit 2
        ;;
esac

[ -e "$PLUGIN/Zyxdrasil.clap" ] || { echo "install: no DAW plugin yet: run linux/build.sh" >&2; exit 1; }

for f in "${PUT[@]}"; do
    mkdir -p "$(dirname "$f")"
    if [ -e "$f" ] && [ ! -L "$f" ]; then
        echo "install: $f is there already (a copy, not a link): leaving it" >&2
        continue
    fi
    ln -sfn "$PLUGIN/$(basename "$f")" "$f"
    echo "install: $f"
done

mkdir -p "$(dirname "$MENU")"
cat > "$MENU" <<END
[Desktop Entry]
Type=Application
Name=Zyxdrasil
GenericName=Tracker
Comment=Zyxdrasil, the tracker for norns, on this computer
Exec="$REPO/linux/zyxdrasil.sh"
Icon=$REPO/linux/zyxdrasil-icon.png
StartupWMClass=zyxdrasil
Terminal=false
Categories=AudioVideo;Audio;Music;
END
echo "install: $MENU"
