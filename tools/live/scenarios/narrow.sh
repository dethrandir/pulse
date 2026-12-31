# A prompt as wide as the pane stays whole through Alt+Q and closing again, also with text on the line.
setup() {
    cat >"$HOME/.zshrc" <<'Z'
unset HISTFILE
setopt prompt_subst
RPROMPT=
# Two lines, the first one exactly as wide as the pane.
PROMPT=$'%F{blue}~/work %f${(l:COLUMNS-12::-:):-} %F{magenta}end%f\n> '
Z
}
main() {
    run 'clear; echo one; echo two'; sleep 1; shot 1
    alt 16; sleep 2; shot 2
    altsh 16; sleep 2; shot 3
    text 'echo half typed words that go on and on to the end and then keep going well past the width of half a window'; sleep 0.5; shot 4
    alt 16; sleep 2; shot 5
    altsh 16; sleep 2; shot 6
    cpu 'idle after resizes'
}
