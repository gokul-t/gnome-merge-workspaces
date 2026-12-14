#!/usr/bin/env bash
#
# Install the extension for the current user and bind it to a shortcut.
#
#   ./install.sh              # Super+M
#   BINDING='<Super>w' ./install.sh
#
set -euo pipefail

UUID=merge-workspaces@gokult
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
EXT_SRC="$SRC/extension"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$UUID"

BINDING=${BINDING:-<Super>m}
SLOT=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/merge-workspaces/
ITEMS=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
COMMAND="gdbus call --session \
--dest org.gnome.Shell \
--object-path /org/gnome/Shell/Extensions/MergeWorkspaces \
--method org.gnome.Shell.Extensions.MergeWorkspaces.Toggle"

if [ ! -f "$EXT_SRC/metadata.json" ]; then
    echo "extension/metadata.json is missing; run this from the repository." >&2
    exit 1
fi

# 1. Link the extension into the user extensions directory.
mkdir -p "$(dirname "$DEST")"
if [ -L "$DEST" ]; then
    rm "$DEST"
elif [ -e "$DEST" ]; then
    echo "$DEST exists and is not a symlink; move it away first." >&2
    exit 1
fi
ln -s "$EXT_SRC" "$DEST"
echo "linked $DEST -> $EXT_SRC"

# 2. Register the custom shortcut, keeping any shortcuts already configured.
current=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
case "$current" in
    *"$SLOT"*) ;;
    '@as []'|'[]'|'') gsettings set org.gnome.settings-daemon.plugins.media-keys \
        custom-keybindings "['$SLOT']" ;;
    *) gsettings set org.gnome.settings-daemon.plugins.media-keys \
        custom-keybindings "$(printf '%s' "$current" | sed "s#]#, '$SLOT']#")" ;;
esac

gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$SLOT" \
    name "'Merge workspaces'"
gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$SLOT" \
    command "'$COMMAND'"
gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$SLOT" \
    binding "'$BINDING'"
echo "bound $BINDING to the toggle"

# 3. Enable it. A brand new directory is only picked up by a fresh shell, and
#    Wayland cannot restart the shell in place, so a logout may be required.
if command -v gnome-extensions >/dev/null 2>&1; then
    if ! gnome-extensions enable "$UUID" 2>/dev/null; then
        echo
        echo "Log out and back in once so GNOME Shell picks up the new extension,"
        echo "then '$BINDING' will work. It is already marked enabled."
    fi
fi
