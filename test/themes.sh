#!/bin/bash
# Checks that Wayside's Settings window follows the theme picked in its Appearance group.
#
#   test/themes.sh            run the checks (screenshots land in $WORK/shots)
#
# Runs the extension from this folder in a headless nested GNOME Shell with a
# throwaway HOME, opens Settings, then changes the theme, light or dark and the
# accent, and checks the window's background and accent colors against the ones
# the shared Sedge kit (sedge/themes.js) gives for that choice.
#
# Needs: gnome-shell, dbus-run-session, glib-compile-schemas, gdbus, gjs, python3 with PIL.
set -u

UUID=wayside@webhookstudios.github.io
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(realpath -m "${WORK:-$(mktemp -d)}")"
glib-compile-schemas "$ROOT/$UUID/schemas"

export HOME="$WORK/home"
# Settings live in a private dconf: the throwaway HOME, runtime dir and session bus keep
# it apart from the real one. (The keyfile backend needs a file monitor to see changes
# made by another process, and a machine short of inotify instances has none.)
export GSETTINGS_BACKEND=dconf
export GSETTINGS_SCHEMA_DIR="$ROOT/$UUID/schemas"
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache"
unset DISPLAY WAYLAND_DISPLAY
# A private runtime dir keeps the nested shell away from the real session.
# (It has to be a short path: the Wayland socket name has a length limit.)
XDG_RUNTIME_DIR="$(mktemp -d /tmp/wsrun.XXXXXX)"
export XDG_RUNTIME_DIR
trap 'fusermount3 -uz "$XDG_RUNTIME_DIR/doc" 2>/dev/null; rm -rf "$XDG_RUNTIME_DIR" 2>/dev/null || true' EXIT
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/gnome-shell/extensions" "$XDG_CACHE_HOME"
ln -sfn "$ROOT/$UUID" "$XDG_DATA_HOME/gnome-shell/extensions/$UUID"

LOG="$WORK/shell.log"
echo "work dir: $WORK"
export LOG WORK UUID ROOT
dbus-run-session -- bash "$ROOT/test/themes-inner.sh" 2> "$WORK/session.log"
