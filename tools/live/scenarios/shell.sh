setup() {
    printf '\nexport LIVE_STARTUP=loaded\n' >> "$HOME/.zshrc"
}

main() {
    run '[[ $LIVE_STARTUP == loaded && $TERM_PROGRAM == Pulse && -S $PULSE_SOCKET ]] && pulse status working live && readlink "$(command -v pulse)" > "$HOME/pulse-path"'
    sleep 0.7
    test "$(cat "$HOME/pulse-path")" = "$PT_BIN" || return 1
    test -s "$HOME/.cache/pulse/shell/zsh/integration.zsh" || return 1
    run 'clear; echo shell-integration'
    sleep 0.5
    shot shell
}
