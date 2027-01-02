main() {
    notifyd || return 1
    notif show
    "$PT_BIN" notify 'live notification <&>' || return 1
    sleep 1
    grep -q 'live notification &lt;&amp;&gt;' "$PT_OUT/notify.log" || return 1
    shot before-click
    notif click
    grep -q 'CLICK 1 token True' "$PT_OUT/notify.log" || return 1
    shot clicked
    test "$(kdotool getactivewindow)" = "$WIN"
}
