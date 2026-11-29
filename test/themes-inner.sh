#!/bin/bash
# Second half of themes.sh, run inside the private D-Bus session.
set -u
FAILS=0
SCHEMA=org.gnome.shell.extensions.wayside
mkdir -p "$WORK/shots"

eval_js() {
    timeout 15 gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
        --method org.gnome.Shell.Eval "$1" 2>&1
}

# Unwraps the string an Eval returned.
result() {
    sed -n "s/^(true, '\"\(.*\)\"')$/\1/p"
}

set_key() {
    gsettings set "$SCHEMA" "$1" "$2"
}

# "window_bg accent_bg" from the shared kit, for the current keys on a light desktop.
expected() {
    # gjs runs a module from a file only, not from standard input.
    cat > "$WORK/expected.js" <<EOF
import Gio from 'gi://Gio';
import {palette} from 'file://$ROOT/$UUID/sedge/themes.js';
const s = new Gio.Settings({schema_id: '$SCHEMA'});
const state = {theme: s.get_string('theme'), scheme: s.get_string('scheme'), accent: s.get_string('accent')};
const [pal] = palette(state, false);
print([pal.window_bg, pal.accent_bg].join(' '));
EOF
    gjs -m "$WORK/expected.js"
}

# Saves a screenshot of the whole screen to $WORK/shots/<name>.png.
shot() {
    sleep 1.5
    eval_js "(() => {
        const Gio = imports.gi.Gio;
        const Shell = imports.gi.Shell;
        const stream = Gio.File.new_for_path('$WORK/shots/$1.png').replace(null, false, 0, null);
        new Shell.Screenshot().screenshot(false, stream, (s, res) => {
            s.screenshot_finish(res);
            stream.close(null);
        });
        return 'ok';
    })()" > /dev/null
    sleep 1.5
}

# Share of the Settings window that has the background color, and the number of
# pixels in the accent color (the switches that are on).
measure() {
    python3 - "$WORK/shots/$1.png" "$RECT" "$2" "$3" <<'EOF'
import sys
from PIL import Image
path, rect, bg, accent = sys.argv[1:5]
x, y, w, h = map(int, rect.split())
img = Image.open(path).convert('RGB').crop((x, y, x + w, y + h))
hexrgb = lambda s: tuple(int(s.lstrip('#')[i:i + 2], 16) for i in (0, 2, 4))
near = lambda a, b: all(abs(p - q) <= 2 for p, q in zip(a, b))
bg, accent = hexrgb(bg), hexrgb(accent)
counts = img.getcolors(w * h)
total = w * h
bg_share = sum(n for n, c in counts if near(c, bg)) / total
accent_px = sum(n for n, c in counts if near(c, accent))
print(f'{bg_share:.2f} {accent_px}')
EOF
}

check() {
    local label=$1 name=$2 want bg accent got share px
    want=$(expected)
    bg=${want% *}
    accent=${want#* }
    shot "$name"
    got=$(measure "$name" "$bg" "$accent")
    share=${got% *}
    px=${got#* }
    if python3 -c "import sys; sys.exit(0 if $share >= 0.15 and $px >= 300 else 1)"; then
        echo "PASS  $label: background $bg on $share of the window, accent $accent on $px px"
    else
        echo "FAIL  $label: background $bg on $share of the window, accent $accent on $px px"
        FAILS=$((FAILS + 1))
    fi
}

# Safety: only ever write to the private dconf in the throwaway HOME.
case "$XDG_CONFIG_HOME" in "$WORK"/*) ;; *) echo "refusing: XDG_CONFIG_HOME is not under $WORK"; exit 1;; esac
gsettings set org.gnome.shell enabled-extensions "['$UUID']"
gsettings set org.gnome.shell welcome-dialog-last-shown-version "'999'"

gnome-shell --headless --wayland --no-x11 --unsafe-mode --virtual-monitor 1280x900 \
    > "$LOG" 2>&1 &
SHELL_PID=$!
for _ in $(seq 1 60); do
    eval_js 'Main.layoutManager._startingUp' | grep -q "'false'" && break
    sleep 0.5
done
sleep 2

WAYLAND_DISPLAY=wayland-0 gnome-extensions prefs "$UUID" >> "$LOG" 2>&1 &
for _ in $(seq 1 30); do
    eval_js "global.display.list_all_windows().some(w => w.title === 'Wayside')" | grep -q true && break
    sleep 0.5
done
eval_js "(() => {
    const w = global.display.list_all_windows().find(w => w.title === 'Wayside');
    w.move_resize_frame(false, 320, 40, 640, 820);
    return 'ok';
})()" > /dev/null
sleep 1.5
RECT=$(eval_js "(() => {
    const r = global.display.list_all_windows().find(w => w.title === 'Wayside').get_frame_rect();
    return [r.x, r.y, r.width, r.height].join(' ');
})()" | result)
echo "Settings window at: $RECT"

gsettings set org.gnome.desktop.interface color-scheme default
check "Sedge (the default)" sedge
set_key theme "'ember'"
check "Ember (always dark)" ember
set_key theme "'sky'"
check "Sky (always light)" sky
set_key theme "'sedge'"
set_key scheme "'dark'"
check "Sedge set to Dark" sedge-dark
set_key scheme "'system'"
set_key accent "'#b4412f'"
check "Sedge with the Brick accent" accent

kill "$SHELL_PID" 2>/dev/null
wait "$SHELL_PID" 2>/dev/null

ERRORS=$(cat "$LOG" "$WORK/session.log" 2>/dev/null | grep -c -E 'JS ERROR|Gjs-CRITICAL|wayside.*(Error|error)')
echo "JS errors in the logs: $ERRORS"
[ "$ERRORS" -eq 0 ] || grep -h -E 'JS ERROR|Gjs-CRITICAL|wayside.*(Error|error)' "$LOG" "$WORK/session.log" | head -20
[ "$FAILS" -eq 0 ] && [ "$ERRORS" -eq 0 ] && echo "ALL PASSED" || { echo "$FAILS check(s) failed"; exit 1; }
