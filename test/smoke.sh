#!/usr/bin/env bash
#
# Smoke test against a real (but throwaway) GNOME Shell and a real window.
#
# This is the test that catches API drift: the extension's collect() runs over
# live Meta.Window objects, so anything mutter renamed or dropped shows up here
# as a D-Bus error or a JS error instead of as a dead shortcut in your session.
#
# Use:  ./test/smoke.sh
#
set -u

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/merge-workspaces-smoke-XXXXXX")
UUID=merge-workspaces@gokult

# The whole test runs in its own session bus, runtime dir, config home and dconf
# database, as its own process group. It cannot reach the session you are
# logged into, and it cannot write to your dconf.
export XDG_RUNTIME_DIR=$ROOT/runtime
export XDG_CONFIG_HOME=$ROOT/config
export XDG_DATA_HOME=$ROOT/data
export DCONF_PROFILE=$ROOT/dconf-profile
RT=$XDG_RUNTIME_DIR
mkdir -p "$RT" "$XDG_CONFIG_HOME"
chmod 700 "$RT"
echo 'user-db:test' >"$DCONF_PROFILE"

# Use this checkout, not whatever happens to be installed.
EXT=$XDG_DATA_HOME/gnome-shell/extensions/$UUID
mkdir -p "$(dirname "$EXT")"
cp -r "$SRC/extension" "$EXT"
glib-compile-schemas "$EXT/schemas" || exit 1

setsid dbus-run-session -- env UUID="$UUID" bash -c '
    export XDG_RUNTIME_DIR='"$RT"' XDG_CONFIG_HOME='"$XDG_CONFIG_HOME"' DCONF_PROFILE='"$DCONF_PROFILE"'
    echo "$DBUS_SESSION_BUS_ADDRESS" > '"$ROOT"'/bus
    # Enable the extension in this throwaway database only.
    gsettings set org.gnome.shell enabled-extensions "[\"$UUID\"]"
    exec /usr/bin/gnome-shell --headless --wayland --virtual-monitor=1280x800
' >"$ROOT/shell.log" 2>&1 &
LAUNCHER=$!
LOG=$ROOT/shell.log

PROBE=""
cleanup() {
    [ -n "$PROBE" ] && kill "$PROBE" 2>/dev/null
    kill -TERM -"$LAUNCHER" 2>/dev/null
    sleep 1
    kill -KILL -"$LAUNCHER" 2>/dev/null
    rm -rf "$ROOT"
}
trap cleanup EXIT

for _ in $(seq 1 160); do [ -s "$ROOT/bus" ] && break; sleep 0.25; done
# Everything below talks to the throwaway shell, never to a live session.
export DBUS_SESSION_BUS_ADDRESS=$(cat "$ROOT/bus")

for _ in $(seq 1 160); do
    gdbus call --session --dest org.gnome.Shell.Extensions \
        --object-path /org/gnome/Shell/Extensions \
        --method org.gnome.Shell.Extensions.ListExtensions >/dev/null 2>&1 && break
    sleep 0.25
done

ext_state() {
    gdbus call --session --dest org.gnome.Shell.Extensions \
        --object-path /org/gnome/Shell/Extensions \
        --method org.gnome.Shell.Extensions.GetExtensionInfo "$UUID" 2>&1 \
        | tr ',' '\n' | sed -n "s/.*'state': *<\([0-9.]*\)>.*/\1/p"
}

for _ in $(seq 1 160); do
    [ "$(ext_state)" = "1.0" ] && break
    sleep 0.25
done

case "$(ext_state)" in
    1.0) ;;
    3.0) echo "FAIL  the extension failed to load" >&2
         grep -iE "JS ERROR|CRITICAL" "$LOG" | head -5 >&2
         exit 1 ;;
    *)   echo "FAIL  the extension never became active (state '$(ext_state)')" >&2
         grep -iE "JS ERROR|CRITICAL" "$LOG" | head -5 >&2
         exit 1 ;;
esac

SOCK=$(ls "$RT" | grep -m1 '^wayland-')
[ -n "$SOCK" ] || { echo "FAIL  no wayland socket" >&2; exit 1; }

call() {
    gdbus call --session --dest org.gnome.Shell \
        --object-path /org/gnome/Shell/Extensions/MergeWorkspaces \
        --method "org.gnome.Shell.Extensions.MergeWorkspaces.$1" 2>&1
}

fail=0
report() {
    if [ "$1" -eq 0 ]; then
        echo "PASS  $2"
    else
        echo "FAIL  $2${3:+  ($3)}"
        fail=1
    fi
}

js_errors() { grep -c "JS ERROR" "$LOG" 2>/dev/null || true; }

start_probe() {
    WAYLAND_DISPLAY="$SOCK" GDK_BACKEND=wayland GTK_A11Y=none \
        gjs -m "$SRC/test/probe.mjs" >>"$ROOT/probe.log" 2>&1 &
}

start_probe
PROBE=$!
sleep 3

state=$(call GetState)
windows=$(printf '%s' "$state" | grep -o '"wmClass"' | wc -l)
report "$([ "$windows" -ge 1 ] && echo 0 || echo 1)" \
    "a live window is visible to the extension" "${state:0:160}"

# collect() runs get_frame_rect, get_maximize_flags and is_fullscreen for that
# window before the merge bails out on "only one workspace is occupied".
#
# An exception inside a D-Bus method is answered as a D-Bus error rather than
# written to the shell log, so the reply itself has to be checked too.
before=$(js_errors)
reply=$(call Toggle)
sleep 1
after=$(js_errors)
report "$( [ "$reply" = "()" ] && [ "$after" -eq "$before" ] && echo 0 || echo 1 )" \
    "toggling a live window throws nothing" "$reply"

start_probe
PROBE2=$!
sleep 3
before=$(js_errors)
reply=$(call Toggle)
sleep 1
after=$(js_errors)
report "$( [ "$reply" = "()" ] && [ "$after" -eq "$before" ] && echo 0 || echo 1 )" \
    "two windows and two toggles throw nothing" "$reply"

report "$(call GetState | grep -q '"merged":false' && echo 0 || echo 1)" \
    "one occupied workspace is not reported as merged" "$(call GetState)"

kill "$PROBE" "$PROBE2" 2>/dev/null

if [ "$fail" -eq 0 ]; then
    echo
    echo "smoke test passed"
fi
exit "$fail"
