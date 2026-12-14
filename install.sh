#!/usr/bin/env bash
#
# Install the extension for the current user, link the `merge-workspaces`
# helper and optionally register a GNOME custom shortcut.
#
#   ./install.sh                              # shortcut Super+M
#   ./install.sh --binding '<Super>w'         # your own shortcut
#   ./install.sh --binding '<Super><Shift>j'
#   ./install.sh --no-binding                 # no GNOME shortcut, bind it yourself
#   ./install.sh --no-cli                     # skip ~/.local/bin/merge-workspaces
#
set -euo pipefail

UUID=merge-workspaces@gokult
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
EXT_SRC="$SRC/extension"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$UUID"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
BIN_NAME=merge-workspaces

SLOT=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/merge-workspaces/
ITEMS=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
COMMAND="gdbus call --session \
--dest org.gnome.Shell \
--object-path /org/gnome/Shell/Extensions/MergeWorkspaces \
--method org.gnome.Shell.Extensions.MergeWorkspaces.Toggle"

BINDING=${BINDING:-<Super>m}
BIND=1
CLI=1

usage() {
    cat <<'EOF'
Usage: ./install.sh [options]

  -b, --binding KEY   register a GNOME custom shortcut (default: <Super>m)
  -n, --no-binding    do not register a GNOME shortcut; bind it yourself
      --no-cli        skip the ~/.local/bin/merge-workspaces helper
  -h, --help          show this help

Examples:
  ./install.sh --binding '<Super>w'
  ./install.sh --binding '<Super><Shift>j'
  ./install.sh --no-binding
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        -b|--binding)
            [ $# -ge 2 ] || { echo "--binding needs a value, e.g. --binding '<Super>w'" >&2; exit 2; }
            BINDING=$2
            BIND=1
            shift 2
            ;;
        -n|--no-binding) BIND=0; shift ;;
        --no-cli) CLI=0; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ ! -f "$EXT_SRC/metadata.json" ]; then
    echo "extension/metadata.json is missing; run this from the repository." >&2
    exit 1
fi

drop_shortcut() {
    dconf reset -f "$SLOT" 2>/dev/null || true

    current=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
    case "$current" in
        *"$SLOT"*)
            gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
                "$(printf '%s' "$current" \
                    | sed "s#'$SLOT', ##; s#, '$SLOT'##; s#\['$SLOT'\]#[]#")"
            ;;
    esac
}

add_shortcut() {
    current=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
    case "$current" in
        *"$SLOT"*) ;;
        '@as []'|'[]'|'')
            gsettings set org.gnome.settings-daemon.plugins.media-keys \
                custom-keybindings "['$SLOT']"
            ;;
        *)
            gsettings set org.gnome.settings-daemon.plugins.media-keys \
                custom-keybindings "$(printf '%s' "$current" | sed "s#]#, '$SLOT']#")"
            ;;
    esac

    gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$SLOT" \
        name "'Merge workspaces'"
    gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$SLOT" \
        command "'$COMMAND'"
    gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$SLOT" \
        binding "'$BINDING'"
}

# 1. Link the extension into the user extensions directory.
mkdir -p "$(dirname "$DEST")"
if [ -L "$DEST" ]; then
    rm "$DEST"
elif [ -e "$DEST" ]; then
    echo "$DEST exists and is not a symlink; move it away first." >&2
    exit 1
fi
ln -s "$EXT_SRC" "$DEST"
echo "extension: $DEST -> $EXT_SRC"

# 2. Link the command helper used by remappers and scripts.
if [ "$CLI" -eq 1 ]; then
    mkdir -p "$BIN_DIR"
    ln -sf "$SRC/bin/$BIN_NAME" "$BIN_DIR/$BIN_NAME"
    echo "helper:    $BIN_DIR/$BIN_NAME -> $SRC/bin/$BIN_NAME"
    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) echo "note:      $BIN_DIR is not in PATH, so '$BIN_NAME' will not resolve" ;;
    esac
fi

# 3. Register, update or remove the shortcut.
if [ "$BIND" -eq 1 ]; then
    add_shortcut
    echo "shortcut:  $BINDING"
else
    drop_shortcut
    echo "shortcut:  none (bind it yourself, e.g. from xremap)"
fi

# 4. Enable it. A brand new directory is only picked up by a fresh shell, and
#    Wayland cannot restart the shell in place, so a logout may be required.
if command -v gnome-extensions >/dev/null 2>&1; then
    if ! gnome-extensions enable "$UUID" 2>/dev/null; then
        echo
        echo "Log out and back in once so GNOME Shell picks up the new extension."
        echo "It is already marked enabled."
    fi
fi
