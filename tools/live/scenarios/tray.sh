# Tests the Linux drop-down system tray icon, StatusNotifierItem + com.canonical.dbusmenu,
# real KDE kglobalaccel F12 pause/unpause/quit pass-through, tray host restart,
# settings live reload, quit warning with a running program, and no-tray-host fallback.

pre_setup() {
    # Ensure we are strictly on the harness private session bus.
    case "${DBUS_SESSION_BUS_ADDRESS:-}" in
        unix:path="$XDG_RUNTIME_DIR"/*) ;;
        *) echo "tray.sh: refusing to run outside private bus ($DBUS_SESSION_BUS_ADDRESS)"; exit 1 ;;
    esac

    local data="${XDG_DATA_HOME:-$HOME/.local/share}"
    mkdir -p "$data/applications"
    cat >"$data/applications/pulse-toggle.desktop" <<D
[Desktop Entry]
Type=Application
Name=Pulse drop-down
Exec=$PT_BIN toggle
Icon=pulse
Terminal=false
NoDisplay=true
StartupNotify=false
X-KDE-Shortcuts=F12
D
}

setup() {
    config <<'C'
[drop_down]
enabled = true
tray = true
C
}

_start_tray() {
    rm -f "$XDG_RUNTIME_DIR/tray.in"
    mkfifo "$XDG_RUNTIME_DIR/tray.in" || return 1
    /usr/bin/python3 -I "$PT_HERE/faketray.py" "$PT_OUT" <"$XDG_RUNTIME_DIR/tray.in" \
        >>"$PT_OUT/tray.log" 2>>"$PT_OUT/session.log" &
    TRAY_PID=$!
    exec 8>"$XDG_RUNTIME_DIR/tray.in"
    for _ in $(seq 40); do grep -q "WATCHER_READY" "$PT_OUT/tray.log" 2>/dev/null && return 0; sleep 0.1; done
    echo "tray watcher did not start"
    return 1
}

_stop_tray() {
    [ -n "${TRAY_PID:-}" ] || return 0
    echo "quit" >&8 2>/dev/null || true
    exec 8>&- 2>/dev/null || true
    wait "$TRAY_PID" 2>/dev/null || true
    TRAY_PID=
}

_tray_cmd() {
    echo "$1" >&8
    sleep "${2:-0.4}"
}

_drop_pid() {
    local p
    for p in /proc/[0-9]*; do
        grep -qzF "PULSE_LIVE_RUN=$PULSE_LIVE_RUN" "$p/environ" 2>/dev/null || continue
        tr '\0' ' ' <"$p/cmdline" 2>/dev/null | grep -qF -- "$PT_BIN --drop-down" && { echo "${p#/proc/}"; return 0; }
    done
    return 0
}

_wait_drop_alive() {
    for _ in $(seq 50); do
        [ -S "$XDG_RUNTIME_DIR/pulse-terminal/drop-down-wl.ctl" ] && [ -n "$(_drop_pid)" ] && return 0
        sleep 0.1
    done
    return 1
}

_wait_drop_gone() {
    for _ in $(seq 50); do
        [ -z "$(_drop_pid)" ] && return 0
        sleep 0.1
    done
    return 1
}

_f12_count() {
    local c
    c=$(grep -c '^KEY F12$' "$PT_OUT/keysink.log" 2>/dev/null) || c=0
    echo "$c"
}

_drop_cpu() {
    local p=$1 a b
    a=$(awk '{print $14+$15}' "/proc/$p/stat") || return
    sleep 2
    b=$(awk '{print $14+$15}' "/proc/$p/stat") || return
    echo "$((b - a))"
}

_focus_sink() {
    if [ -n "${SINK_WIN:-}" ]; then
        kdotool windowactivate "$SINK_WIN" >/dev/null 2>&1 || true
        sleep 0.25
    fi
}

main() {
    local status=0
    local data="${XDG_DATA_HOME:-$HOME/.local/share}"

    # 1. Start fake tray host and verify the normal Pulse window does NOT register a tray icon.
    _start_tray || return 1
    sleep 0.5
    if grep -q "REGISTERED" "$PT_OUT/tray.log"; then
        echo "FAIL: normal Pulse window registered a tray icon"
        return 1
    fi
    echo "PASS: normal window has no tray icon"

    # Wait for kglobalacceld (started by KWin) to load pulse-toggle.desktop.
    for _ in $(seq 40); do
        gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
            --method org.kde.KGlobalAccel.getComponent "pulse-toggle.desktop" >/dev/null 2>&1 && break
        sleep 0.1
    done
    local kga_info
    kga_info=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
        --method org.kde.KGlobalAccel.allActionsForComponent "[\"pulse-toggle.desktop\", \"\", \"\", \"\"]" 2>&1 || true)
    echo "kglobalaccel pulse-toggle.desktop: $kga_info"
    gdbus call --session --dest org.kde.kglobalaccel --object-path /component/pulse_toggle_desktop \
        --method org.kde.kglobalaccel.Component.isActive 2>&1 || true

    # Start KeySink window to prove F12 reaches focused apps when paused or quit.
    /usr/bin/python3 -I "$PT_HERE/keysink.py" >"$PT_OUT/keysink.log" 2>&1 &
    SINK_PID=$!
    for _ in $(seq 40); do
        SINK_WIN=$(kdotool search --name "^KeySink$" 2>/dev/null | head -n 1 || true)
        [ -n "$SINK_WIN" ] && break
        sleep 0.1
    done
    [ -n "${SINK_WIN:-}" ] || { echo "FAIL: KeySink window did not appear"; return 1; }
    _focus_sink

    # 2. Start drop-down hidden, confirm tray registration, measure hidden idle CPU.
    "$PT_BIN" --drop-down --hidden >>"$PT_OUT/drop.log" 2>&1 &
    _wait_drop_alive || { echo "FAIL: drop-down did not start hidden"; return 1; }
    for _ in $(seq 40); do grep -q "REGISTERED" "$PT_OUT/tray.log" && break; sleep 0.1; done
    grep -q "REGISTERED" "$PT_OUT/tray.log" || { echo "FAIL: drop-down did not register tray icon"; return 1; }
    echo "PASS: drop-down registered tray icon"

    DROP_PID=$(_drop_pid)
    sleep 1.5
    echo "hidden drop-down with tray cpu (settled): $(_drop_cpu "$DROP_PID") cpu ticks in 2 s"

    # 3. Press F12 while active -> drop-down opens, KeySink does NOT receive F12.
    _focus_sink
    local k0=$(_f12_count)
    $F k 88 # F12
    sleep 1.0
    local k1=$(_f12_count)
    [ "$k1" -eq "$k0" ] || { echo "FAIL: KeySink got F12 while active ($k0 -> $k1)"; return 1; }
    shot open-by-f12
    _tray_cmd "inspect normal" 0.5
    grep -q '"label": "Hide"' "$PT_OUT/tray.log" || { echo "FAIL: menu did not show Hide when open"; return 1; }
    grep -q '"label": "Pause shortcut (F12)"' "$PT_OUT/tray.log" || { echo "FAIL: menu missing Pause shortcut (F12)"; return 1; }
    grep -q '"label": "New window"' "$PT_OUT/tray.log" || { echo "FAIL: menu missing New window"; return 1; }
    grep -q '"label": "Settings"' "$PT_OUT/tray.log" || { echo "FAIL: menu missing Settings"; return 1; }
    grep -q '"label": "Quit"' "$PT_OUT/tray.log" || { echo "FAIL: menu missing Quit"; return 1; }
    echo "PASS: F12 opens drop-down and menu layout verified"

    # A host may ask for the layout without waiting for AboutToShow to be answered.
    _tray_cmd "burst" 3
    grep -q "BURST_OK" "$PT_OUT/tray.log" || { echo "FAIL: a menu call was left unanswered: $(grep BURST "$PT_OUT/tray.log")"; return 1; }
    echo "PASS: menu calls sent together are all answered"

    # 4. Left-click tray icon hides the drop-down and flips label to Show.
    _tray_cmd "click" 0.8
    _tray_cmd "inspect hidden" 0.4
    grep -q 'MENU hidden.*"label": "Show"' "$PT_OUT/tray.log" || { echo "FAIL: menu did not flip to Show after hide"; return 1; }
    echo "PASS: left-click hides drop-down"

    # 5. Pause shortcut via tray menu (id 5) -> icon updates, F12 passes through to KeySink!
    _tray_cmd "menu 5" 0.5
    _tray_cmd "inspect paused" 0.5
    grep -q 'MENU paused.*"toggle-state": 1' "$PT_OUT/tray.log" || { echo "FAIL: pause checkbox not checked"; return 1; }
    cmp -s "$PT_OUT/icon-normal-22.png" "$PT_OUT/icon-paused-22.png" && { echo "FAIL: paused icon identical to normal"; return 1; }
    _focus_sink
    local k2=$(_f12_count)
    $F k 88 # F12 while paused
    sleep 0.6
    local k3=$(_f12_count)
    [ "$k3" -gt "$k2" ] || { echo "FAIL: KeySink did NOT receive F12 while paused ($k2 -> $k3)"; return 1; }
    _tray_cmd "inspect paused-check" 0.4
    grep -q 'MENU paused-check.*"label": "Show"' "$PT_OUT/tray.log" || { echo "FAIL: F12 opened drop-down while paused"; return 1; }
    echo "PASS: pause -> F12 does not open Pulse AND KeySink receives F12"

    # 6. Unpause via tray menu (id 5) -> F12 opens drop-down again and does NOT reach KeySink.
    _tray_cmd "menu 5" 0.5
    _tray_cmd "inspect unpaused" 0.4
    grep -q 'MENU unpaused.*"toggle-state": 0' "$PT_OUT/tray.log" || { echo "FAIL: pause checkbox still checked"; return 1; }
    _focus_sink
    local k4=$(_f12_count)
    $F k 88 # F12 after unpause
    sleep 0.8
    local k5=$(_f12_count)
    [ "$k5" -eq "$k4" ] || { echo "FAIL: KeySink got F12 after unpause ($k4 -> $k5)"; return 1; }
    _tray_cmd "inspect unpaused-open" 0.4
    grep -q 'MENU unpaused-open.*"label": "Hide"' "$PT_OUT/tray.log" || { echo "FAIL: F12 did not open drop-down after unpause"; return 1; }
    echo "PASS: unpause -> F12 opens drop-down again"

    # 7. Tray host restart -> re-registers via NameOwnerChanged.
    local regs_before=$(grep -c "REGISTERED" "$PT_OUT/tray.log")
    _stop_tray
    sleep 0.4
    _start_tray || return 1
    for _ in $(seq 40); do
        [ "$(grep -c "REGISTERED" "$PT_OUT/tray.log")" -gt "$regs_before" ] && break
        sleep 0.1
    done
    [ "$(grep -c "REGISTERED" "$PT_OUT/tray.log")" -gt "$regs_before" ] || { echo "FAIL: did not re-register after tray host restart"; return 1; }
    echo "PASS: tray host restart re-registered icon"

    # 8. Live reload: [drop_down] tray = false hides icon (and unpauses); tray = true brings it back.
    local regs_mid=$(grep -c "REGISTERED" "$PT_OUT/tray.log")
    config <<'C'
[drop_down]
enabled = true
tray = false
C
    for _ in $(seq 40); do
        grep -q "UNREGISTERED" "$PT_OUT/tray.log" && break
        sleep 0.1
    done
    grep -q "UNREGISTERED" "$PT_OUT/tray.log" || { echo "FAIL: tray=false did not release SNI name"; return 1; }
    config <<'C'
[drop_down]
enabled = true
tray = true
C
    for _ in $(seq 40); do
        [ "$(grep -c "REGISTERED" "$PT_OUT/tray.log")" -gt "$regs_mid" ] && break
        sleep 0.1
    done
    [ "$(grep -c "REGISTERED" "$PT_OUT/tray.log")" -gt "$regs_mid" ] || { echo "FAIL: tray=true did not re-register"; return 1; }
    sleep 0.3
    echo "PASS: live reload tray=false / tray=true"

    # 9. Quit with a running program shows the close warning instead of killing work silently.
    # Drop-down is currently open from step 6; start sleep 60, hide it, then click Quit.
    run 'sleep 60'
    sleep 0.4
    _tray_cmd "click" 0.6 # hide
    _tray_cmd "menu 7" 0.8 # quit while sleep is running
    [ -n "$(_drop_pid)" ] || { echo "FAIL: drop-down quit silently while sleep 60 was running"; return 1; }
    shot quit-warning
    echo "PASS: quit with running program stays alive and shows close warning"

    # Cancel warning (Esc), stop sleep with Ctrl+C, hide, then Quit cleanly.
    key 1 # Esc
    sleep 0.4
    ctrl 46 # c
    sleep 0.5
    _tray_cmd "click" 0.6 # hide
    _tray_cmd "menu 7" 0.8 # quit cleanly
    _wait_drop_gone || { echo "FAIL: drop-down did not exit on Quit"; return 1; }
    echo "PASS: clean quit exits drop-down"

    # 10. After Quit, pressing F12 does NOT start Pulse AND reaches KeySink!
    _focus_sink
    local k6=$(_f12_count)
    $F k 88 # F12 after quit
    sleep 0.8
    local k7=$(_f12_count)
    [ "$k7" -gt "$k6" ] || { echo "FAIL: KeySink did NOT receive F12 after Quit ($k6 -> $k7)"; return 1; }
    [ -z "$(_drop_pid)" ] || { echo "FAIL: F12 restarted Pulse after Quit"; return 1; }
    echo "PASS: after Quit, F12 does not start Pulse AND KeySink receives F12"

    # 11. Coming back with `pulse toggle` restores the drop-down and re-activates F12.
    "$PT_BIN" toggle || { echo "FAIL: pulse toggle failed after Quit"; return 1; }
    _wait_drop_alive || { echo "FAIL: pulse toggle did not start drop-down"; return 1; }
    sleep 0.8
    _tray_cmd "click" 0.6 # hide
    _focus_sink
    local k8=$(_f12_count)
    $F k 88 # F12 after pulse toggle comeback
    sleep 0.8
    local k9=$(_f12_count)
    [ "$k9" -eq "$k8" ] || { echo "FAIL: KeySink got F12 after pulse toggle comeback ($k8 -> $k9)"; return 1; }
    _tray_cmd "inspect back" 0.4
    grep -q 'MENU back.*"label": "Hide"' "$PT_OUT/tray.log" || { echo "FAIL: F12 did not reopen drop-down after pulse toggle"; return 1; }
    echo "PASS: pulse toggle restores drop-down AND F12 shortcut"

    # 12. No-tray-host case: quit drop-down and watcher, start drop-down with NO StatusNotifierWatcher.
    _tray_cmd "click" 0.5
    _tray_cmd "menu 7" 0.6
    _wait_drop_gone || { echo "FAIL: second quit failed"; return 1; }
    _stop_tray
    "$PT_BIN" --drop-down --hidden >>"$PT_OUT/drop-nowatcher.log" 2>&1 &
    _wait_drop_alive || { echo "FAIL: drop-down failed without tray host"; return 1; }
    sleep 0.8
    [ ! -s "$PT_OUT/drop-nowatcher.log" ] || echo "note: drop-nowatcher.log: $(cat "$PT_OUT/drop-nowatcher.log")"
    echo "PASS: no-tray-host starts cleanly"

    # Clean up extra processes started by this scenario (leave normal PULSE_PID alive for run.sh).
    local dp=$(_drop_pid)
    [ -n "$dp" ] && kill "$dp" 2>/dev/null || true
    kill "${SINK_PID:-}" 2>/dev/null || true
    return $status
}
