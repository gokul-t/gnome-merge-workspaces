#!/usr/bin/env bash
#
# Install the extension for the current user, link the `merge-workspaces`
# helper and optionally set the toggle shortcut.
#
#   ./install.sh                              # shortcut Super+M
#   ./install.sh --binding '<Super>w'         # your own shortcut
#   ./install.sh --binding '<Super><Shift>j'
#   ./install.sh --no-binding                 # unbound, bind it yourself
#   ./install.sh --no-cli                     # skip ~/.local/bin/merge-workspaces
#
# The shortcut is the extension's own `toggle-shortcut` setting, so it can also
# be changed later in the Extensions app (gear icon -> Merge Workspaces).
#
set -euo pipefail

UUID=merge-workspaces@gokult
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
EXT_SRC="$SRC/extension"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$UUID"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
BIN_NAME=merge-workspaces

SHORTCUT_SCHEMA=org.gnome.shell.extensions.merge-workspaces
SHORTCUT_KEY=toggle-shortcut
LEGACY_SLOT=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/merge-workspaces/

# Default to touching nothing: a fresh install falls back to the schema default
# (<Super>m), and re-running after a `git pull` keeps whatever the user picked in
# the Extensions app.
BINDING=${BINDING:-}
BIND=0
CLI=1
EXPLICIT=0

usage() {
    cat <<'EOF'
Usage: ./install.sh [options]

  -b, --binding KEY   set the toggle shortcut (unbound unless you pass this)
  -n, --no-binding    leave the shortcut unbound; bind it yourself
      --no-cli        skip the ~/.local/bin/merge-workspaces helper
  -h, --help          show this help

Without --binding or --no-binding, an existing shortcut is left alone, so
re-running after `git pull` does not undo a choice made in the Extensions app.

The shortcut can also be changed later in the Extensions app:
  Merge Workspaces -> gear icon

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
        -n|--no-binding) BIND=-1; shift ;;
        --no-cli) CLI=0; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

# `BINDING=... ./install.sh` is the older way of setting the same thing.
if [ -n "$BINDING" ]; then
    BIND=1
fi

if [ ! -f "$EXT_SRC/metadata.json" ]; then
    echo "extension/metadata.json is missing; run this from the repository." >&2
    exit 1
fi

# Earlier versions registered a GNOME custom shortcut that shelled out to
# gdbus. The extension now owns the keybinding, so drop the old entry to avoid
# firing the toggle twice.
drop_legacy_shortcut() {
    dconf reset -f "$LEGACY_SLOT" 2>/dev/null || true

    local current
    current=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
    case "$current" in
        *"$LEGACY_SLOT"*)
            gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
                "$(printf '%s' "$current" \
                    | sed "s#'$LEGACY_SLOT', ##; s#, '$LEGACY_SLOT'##; s#\['$LEGACY_SLOT'\]#[]#")"
            echo "migrated:  removed the old custom-shortcut entry"
            ;;
    esac
}

# 1. Compile the GSettings schema the extension and its preferences read.
if [ -d "$EXT_SRC/schemas" ]; then
    if command -v glib-compile-schemas >/dev/null 2>&1; then
        glib-compile-schemas "$EXT_SRC/schemas"
    else
        echo "glib-compile-schemas not found; it ships with glib2." >&2
        exit 1
    fi
fi

# 2. Link the extension into the user extensions directory.
mkdir -p "$(dirname "$DEST")"
if [ -L "$DEST" ]; then
    rm "$DEST"
elif [ -e "$DEST" ]; then
    echo "$DEST exists and is not a symlink; move it away first." >&2
    exit 1
fi
ln -s "$EXT_SRC" "$DEST"
echo "extension: $DEST -> $EXT_SRC"

# 3. Link the command helper used by remappers and scripts.
if [ "$CLI" -eq 1 ]; then
    mkdir -p "$BIN_DIR"
    ln -sf "$SRC/bin/$BIN_NAME" "$BIN_DIR/$BIN_NAME"
    echo "helper:    $BIN_DIR/$BIN_NAME -> $SRC/bin/$BIN_NAME"
    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) echo "note:      $BIN_DIR is not in PATH, so '$BIN_NAME' will not resolve" ;;
    esac
fi

# 4. Set or clear the shortcut through the extension's own schema, so the same
#    key the preferences dialog edits is the one that changes. BIND is 0 when the
#    caller did not ask for anything, in which case the current value is kept.
drop_legacy_shortcut
current_shortcut() {
    gsettings --schemadir "$EXT_SRC/schemas" get "$SHORTCUT_SCHEMA" "$SHORTCUT_KEY" 2>/dev/null
}
case "$BIND" in
    1)
        gsettings --schemadir "$EXT_SRC/schemas" set "$SHORTCUT_SCHEMA" \
            "$SHORTCUT_KEY" "['$BINDING']"
        echo "shortcut:  $BINDING (change it in the Extensions app or with --binding)"
        ;;
    -1)
        gsettings --schemadir "$EXT_SRC/schemas" set "$SHORTCUT_SCHEMA" \
            "$SHORTCUT_KEY" "[]"
        echo "shortcut:  unbound (bind it yourself, e.g. from xremap)"
        ;;
    *)
        value=$(current_shortcut)
        case "$value" in
            '')
                echo "shortcut:  unbound (set one in the Extensions app, or pass --binding)"
                ;;
            '@as []'|'[]')
                echo "shortcut:  unbound (bind it in the Extensions app, or pass --binding)"
                ;;
            *)
                echo "shortcut:  $value"
                echo "           kept; pass --binding to change it"
                ;;
        esac
        ;;
esac

# 5. Enable it. A brand new directory is only picked up by a fresh shell, and
#    Wayland cannot restart the shell in place, so a logout may be required.
if command -v gnome-extensions >/dev/null 2>&1; then
    if ! gnome-extensions enable "$UUID" 2>/dev/null; then
        echo
        echo "Log out and back in once so GNOME Shell picks up the new extension."
        echo "It is already marked enabled."
    fi
fi
