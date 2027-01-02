main() {
    ctrl 51
    sleep 1.2
    shot settings
    click 670 355
    sleep 0.4
    shot fonts
    click 260 405
    grep -Eq '^font = "[^"]+"' "$XDG_CONFIG_HOME/pulse-terminal/pulse.toml" || return 1
    shot selected
}
