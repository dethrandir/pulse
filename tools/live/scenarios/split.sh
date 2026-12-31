# Types a command, splits the pane with Alt+Q and types in the new one.
main() {
    run 'echo "hello from the first pane"'
    sleep 0.5
    shot 1
    echo "panes before: $(kids)"
    alt 16 # q
    sleep 1.5
    echo "panes after alt+q: $(kids)"
    run 'echo "and the second"'
    sleep 0.5
    shot 2
    cpu idle
}
