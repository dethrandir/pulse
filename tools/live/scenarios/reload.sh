main() {
    run 'clear; echo settings-reload'
    sleep 0.5
    shot before
    config <<'TOML'
reduced_motion = true
font_size = 23
always_show_bar = true

[keys]
new_pane = "ctrl+shift+t"
TOML
    sleep 2
    shot reloaded
    ctrlsh 20
    sleep 0.7
    test "$(kids)" = 2 || return 1
    shot split
}
