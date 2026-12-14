#!/usr/bin/env bash
#
# Test the preferences dialog against real GTK/libadwaita and real GSettings.
#
# Starts `gnome-shell --headless` in its own session bus, runtime dir, config
# home and dconf database, then runs the real prefs.js widgets on that display
# and drives the shortcut capture dialog.
#
# Use:  ./test/prefs.sh
#
set -u

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/merge-workspaces-prefs-XXXXXX")

# Fully isolated: nothing here reads or writes the dconf database of the session
# you are logged into.
export XDG_RUNTIME_DIR=$ROOT/runtime
export XDG_CONFIG_HOME=$ROOT/config
export DCONF_PROFILE=$ROOT/dconf-profile
RT=$XDG_RUNTIME_DIR
mkdir -p "$RT" "$XDG_CONFIG_HOME"
chmod 700 "$RT"
echo 'user-db:test' >"$DCONF_PROFILE"

for tool in gjs glib-compile-schemas dbus-run-session; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "missing $tool" >&2
        exit 1
    }
done

glib-compile-schemas "$SRC/extension/schemas"

setsid dbus-run-session -- bash -c '
    export XDG_RUNTIME_DIR='"$RT"' XDG_CONFIG_HOME='"$XDG_CONFIG_HOME"' DCONF_PROFILE='"$DCONF_PROFILE"'
    echo "$DBUS_SESSION_BUS_ADDRESS" > '"$ROOT"'/bus
    exec /usr/bin/gnome-shell --headless --wayland --virtual-monitor=1280x800
' >"$ROOT/shell.log" 2>&1 &
LAUNCHER=$!

cleanup() {
    kill -TERM -"$LAUNCHER" 2>/dev/null
    sleep 1
    kill -KILL -"$LAUNCHER" 2>/dev/null
    rm -rf "$ROOT"
}
trap cleanup EXIT

SOCK=""
for _ in $(seq 1 160); do
    SOCK=$(ls "$RT" 2>/dev/null | grep -m1 '^wayland-')
    [ -n "$SOCK" ] && break
    sleep 0.25
done

if [ -z "$SOCK" ]; then
    echo "the headless shell did not start; see:" >&2
    sed -n '1,20p' "$ROOT/shell.log" >&2
    exit 1
fi

# Same private bus and confinements as the shell, so the writes land in the
# throwaway dconf database.
export DBUS_SESSION_BUS_ADDRESS=$(cat "$ROOT/bus")
WAYLAND_DISPLAY="$SOCK" GDK_BACKEND=wayland GTK_A11Y=none \
    gjs -m "$SRC/test/prefs.mjs"
rc=$?

if [ "$rc" -ne 0 ]; then
    echo
    echo "--- shell log ---" >&2
    grep -iE "JS ERROR|CRITICAL" "$ROOT/shell.log" | head -10 >&2
fi

exit "$rc"
