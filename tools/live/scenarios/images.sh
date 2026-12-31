# Pictures: show, scroll, split, workspace switch, clear and the delete commands. Needs ImageMagick and kitty.
setup() {
    magick -size 200x120 xc:'#ff0000' -fill '#0000ff' -draw 'rectangle 0,0 99,119' -fill '#00ff00' -draw 'rectangle 150,0 199,59' "$HOME/t.png"
    magick -size 1400x96 gradient:'#ffff00-#00ffff' "$HOME/wide.png"
}
main() {
    run 'clear; kitty +kitten icat --align left t.png'
    sleep 1.5; shot 1
    cpu 'idle with image'
    run 'seq 1 22'
    sleep 1; shot 2
    run 'clear; kitty +kitten icat --align left wide.png; kitty +kitten icat --align left t.png'
    sleep 1.5; shot 3
    alt 16; sleep 2; shot 4
    cpu 'idle split with images'
    altsh 16; sleep 1.5
    alt 3; sleep 1.5; shot 5
    alt 2; sleep 1.5; shot 6
    run 'clear'; sleep 1; shot 7
    run 'kitty +kitten icat --align left t.png'; sleep 1.5
    run "printf '\\033_Ga=d\\033\\\\'"; sleep 1; shot 8
    run 'clear; printf "\033_Ga=T,f=100,t=f,i=7,c=12,r=4,q=2;%s\033\\" $(printf %s $HOME/t.png | base64 -w0); echo'
    sleep 1; shot 9
    run "printf '\\033_Ga=d,d=I,i=7\\033\\\\'"; sleep 1; shot 10
}
