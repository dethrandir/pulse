# Runs inside the private bus started by run.sh: compositor, Pulse, helpers, then the scenario.

die() { echo "run.sh: $*"; exit 1; }

# Allow a scenario to place desktop files before KWin/kglobalacceld starts (pre_setup).
source "$PT_SCENARIO"
declare -F main >/dev/null || die "the scenario must define main()"
declare -F pre_setup >/dev/null && pre_setup

kwin_wayland --virtual --no-lockscreen --socket wl --width "$PT_WIDTH" --height "$PT_HEIGHT" \
    --output-count "$PT_OUTPUTS" \
    >"$PT_OUT/kwin.log" 2>&1 &
KWIN_PID=$!
for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/wl" ] && break; sleep 0.1; done
[ -S "$XDG_RUNTIME_DIR/wl" ] || die "KWin did not start, see $PT_OUT/kwin.log"
export WAYLAND_DISPLAY=wl
sleep 0.5

# --- helpers for scenarios ---------------------------------------------------

# Ticks of CPU time Pulse used so far.
_ticks() { awk '{print $14+$15}' "/proc/$PULSE_PID/stat"; }
cpu() {
    local a b
    a=$(_ticks) || return; sleep 2; b=$(_ticks) || return
    echo "${1:-cpu}: $((b - a)) cpu ticks in 2 s"
}
pid() { echo "$PULSE_PID"; }
alive() { kill -0 "$PULSE_PID" 2>/dev/null; }
kids() { pgrep -P "$PULSE_PID" | wc -l; }
shot() {
    timeout 6 spectacle -b -n -f -o "$PT_OUT/shot-$1.png" >/dev/null 2>&1
    [ -s "$PT_OUT/shot-$1.png" ] || echo "shot $1 failed"
}
# Window geometry in screen coordinates: WX WY WW WH.
win() {
    local g
    g=$(kdotool getwindowgeometry "$WIN")
    read -r WX WY < <(sed -n 's/.*Position: \([0-9]*\)[0-9.]*,\([0-9]*\).*/\1 \2/p' <<<"$g")
    read -r WW WH < <(sed -n 's/.*Geometry: \([0-9]*\)[0-9.]*x\([0-9]*\).*/\1 \2/p' <<<"$g")
}
# Pointer helpers take coordinates relative to the window.
move() { $F m $((WX + $1)) $((WY + $2)); }
click() { $F m $((WX + $1)) $((WY + $2)) s 60 d s 40 u s 100; }
rclick() { $F m $((WX + $1)) $((WY + $2)) s 60 R s 60 r s 250; }
drag() { $F m $((WX + $1)) $((WY + $2)) s 60 d s 60 m $((WX + $3)) $((WY + $4)) s 60 u s 100; }
text() { $F t "$1"; }
key() { local c; for c; do $F k "$c"; done; }
enter() { $F k 28; }
run() { $F t "$1" k 28; }
alt() { $F D 56 k "$1" U 56 s 120; }
altsh() { $F D 56 D 42 k "$1" U 42 U 56 s 120; }
ctrl() { $F D 29 k "$1" U 29 s 120; }
ctrlsh() { $F D 29 D 42 k "$1" U 42 U 29 s 120; }
opened() { cat "$PT_OUT/xdg-open.log" 2>/dev/null; }
config() {
    mkdir -p "$XDG_CONFIG_HOME/pulse-terminal"
    cat >"$XDG_CONFIG_HOME/pulse-terminal/pulse.toml"
}
# Fake notification service plus a second window to take the focus.
notifyd() {
    mkfifo "$XDG_RUNTIME_DIR/notify.in" || return
    /usr/bin/python3 -I "$PT_HERE/fakenotify.py" <"$XDG_RUNTIME_DIR/notify.in" \
        >"$PT_OUT/notify.log" 2>>"$PT_OUT/session.log" &
    exec 7>"$XDG_RUNTIME_DIR/notify.in"
    sleep 1
}
notif() { echo "$1" >&7; sleep "${2:-1}"; }

# Waits for Pulse's window and focuses it.
start_pulse() {
    local args
    read -ra args <<<"$PT_ARGS"
    (cd "$HOME" && exec "$PT_BIN" "${args[@]}" >>"$PT_OUT/pulse.log" 2>&1) &
    PULSE_PID=$!
    WIN=
    for _ in $(seq 60); do
        alive || die "Pulse exited, see $PT_OUT/pulse.log"
        WIN=$(kdotool search --pid "$PULSE_PID" 2>/dev/null | head -1)
        [ -n "$WIN" ] && break
        sleep 0.1
    done
    [ -n "$WIN" ] || die "Pulse showed no window, see $PT_OUT/pulse.log"
    kdotool windowactivate "$WIN" >/dev/null 2>&1
    sleep 1.5 # first frame and shell prompt
    win
}

# A scenario that defines setup() gets it run before Pulse starts (config files, shell rc).
declare -F setup >/dev/null && setup
start_pulse
move $((WW / 2)) $((WH / 2))
main
status=$?
alive || { echo "Pulse is gone at the end of the scenario"; status=1; }

shots=$(ls -v "$PT_OUT"/shot-*.png 2>/dev/null)
if [ -n "$shots" ]; then
    /usr/bin/python3 -I "$PT_HERE/sheet.py" "$PT_OUT/sheet.png" $shots || echo "no contact sheet"
fi
kill "$PULSE_PID" "$KWIN_PID" 2>/dev/null
exit $status
