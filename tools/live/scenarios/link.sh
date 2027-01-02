setup() {
    config <<'TOML'
always_show_bar = true
reduced_motion = true
TOML
}

main() {
    run 'clear; echo https://example.org/pulse-live'
    sleep 0.6
    move 40 60
    shot link
    "$F" m "$((WX + 40))" "$((WY + 60))" s 100 D 29 d s 80 u U 29
    sleep 0.5
    test "$(opened)" = 'https://example.org/pulse-live'
}
