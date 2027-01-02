main() {
    shot hidden
    "$PT_BIN" toggle || return 1
    sleep 1
    test -S "$XDG_RUNTIME_DIR/pulse-terminal/drop-down-wl.ctl" || return 1
    run 'echo dropdown > "$HOME/target"'
    sleep 0.5
    test "$(cat "$HOME/target")" = dropdown || return 1
    shot shown
    "$PT_BIN" toggle || return 1
    sleep 1
    test "$(kdotool getactivewindow)" = "$WIN" || return 1
    shot hidden-again
}
