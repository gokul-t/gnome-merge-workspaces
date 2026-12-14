#!/usr/bin/env bash
#
# Undo install.sh: disable the extension, drop the symlink and the shortcut.
#
set -euo pipefail

UUID=merge-workspaces@gokult
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$UUID"

SLOT=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/merge-workspaces/
ITEMS=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings

if command -v gnome-extensions >/dev/null 2>&1; then
    gnome-extensions disable "$UUID" 2>/dev/null || true
fi

# Only remove the link if it points at this checkout.
if [ -L "$DEST" ] && [ "$(readlink -f "$DEST")" = "$(readlink -f "$SRC/extension")" ]; then
    rm "$DEST"
    echo "removed $DEST"
fi

dconf reset -f "$SLOT" 2>/dev/null || true

current=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
case "$current" in
    *"$SLOT"*)
        gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
            "$(printf '%s' "$current" | sed "s#'$SLOT', ##; s#, '$SLOT'##; s#\['$SLOT'\]#[]#")"
        ;;
esac

echo "uninstalled; log out to make GNOME Shell drop the loaded code"
