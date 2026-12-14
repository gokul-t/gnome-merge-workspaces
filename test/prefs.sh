#!/usr/bin/env bash
#
# Test the preferences dialog against real GTK/libadwaita.
#
# Starts `gnome-shell --headless` in its own DBus session, its own private
# XDG_RUNTIME_DIR and its own process group, then runs the real prefs.js widgets
# on that display. Only that process group is killed, so a compositor you are
# logged into is never affected.
#
# Use:  ./test/prefs.sh
#
set -u

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/merge-workspaces-test-XXXXXX")
RT=$ROOT/runtime
LOG=$ROOT/shell.log
mkdir -p "$RT"
chmod 700 "$RT"

for tool in gjs glib-compile-schemas; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "missing $tool" >&2
        exit 1
    }
done

glib-compile-schemas "$SRC/extension/schemas"

setsid dbus-run-session -- bash -c '
    export XDG_RUNTIME_DIR='"$RT"'
    exec gnome-shell --headless --wayland --virtual-monitor=1280x800
' >"$LOG" 2>&1 &
LAUNCHER=$!

cleanup() {
    kill -TERM -"$LAUNCHER" 2>/dev/null
    sleep 1
    kill -KILL -"$LAUNCHER" 2>/dev/null
    rm -rf "$ROOT"
}
trap cleanup EXIT

SOCK=""
for _ in $(seq 1 120); do
    SOCK=$(ls "$RT" 2>/dev/null | grep -m1 '^wayland-')
    [ -n "$SOCK" ] && break
    sleep 0.25
done

if [ -z "$SOCK" ]; then
    echo "the headless shell did not start; see:" >&2
    sed -n '1,20p' "$LOG" >&2
    exit 1
fi

# The driver keeps the real XDG_RUNTIME_DIR: GSettings silently drops writes to
# dconf when that points elsewhere. The absolute WAYLAND_DISPLAY reaches the
# throwaway compositor instead.
WAYLAND_DISPLAY="$RT/$SOCK" \
GDK_BACKEND=wayland \
GTK_A11Y=none \
    gjs -m "$SRC/test/prefs.mjs"
rc=$?

if [ "$rc" -ne 0 ]; then
    echo
    echo "--- shell log ---" >&2
    grep -iE "JS ERROR|CRITICAL" "$LOG" | head -10 >&2
fi

exit "$rc"
