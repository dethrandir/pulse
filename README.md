# Pulse

A terminal emulator with a heartbeat, written in [Blood](https://blood-lang.org).

![A failed command tears the terminal text into red and cyan for a moment](docs/images/glitch.png)

> **Very early.** Pulse runs your shell in panes that tile themselves, in up to nine workspaces. Failed commands glitch and long ones beat, in zsh and bash.

## The idea

kitty's looks with Konsole's comfort: a true black background and exact colors, but also a right-click menu and a `Ctrl+C` that copies when something is selected.

Pulse also tells you what happened without a popup:

- **A command failed:** its text glitches for 0.3 seconds. The real text never moves.
- **A long command finished:** the border beats like a heart. Long means ten seconds.
- **You were in another tab:** that tab tells you, see below.

## Panes and tabs

![Three panes in one workspace, with a second workspace in the header bar](docs/images/panes.png)

A new pane takes half of the focused one, along its longer side, in the style of Hyprland. It starts in the same folder. Every workspace is a tab in the header bar.

| Key | Mouse | What it does |
|---|---|---|
| `Alt+Q` | Right-click, New pane | Open a pane |
| `Alt+Shift+Q` | Right-click, Close pane | Close the pane |
| `Alt+arrows` | Click | Focus a pane |
| `Alt+Shift+arrows` | `Alt` and drag | Trade places with another pane |
| | Drag a gap, or `Alt` and right-drag | Resize |
| `Alt+Z` | | Show the pane alone, or bring the others back |
| `Alt+1` to `Alt+9` | Click a tab or `+` | Go to a workspace |
| `Alt+Shift+1` to `Alt+Shift+9` | | Take the pane to a workspace |

The keys cannot be changed yet. `Alt+B`, `Alt+F`, `Alt+C` and `Alt+Enter` always reach your shell.

### News from other tabs

![A finished job, a failed one and one that waits for an answer, each on its tab](docs/images/news.png)

| In another tab | Its tab |
|---|---|
| A long command finished | Beats twice, then stays dim red |
| A command failed | Shakes, then shows `!` |
| A program rang the bell or sent a notification | Breathes |
| A command is running | Shows a grey dot |

The bar comes in for a moment to show the news. After that a short red line stays at the top edge. Opening the tab clears it.

![The news strip under a full terminal: make finished, deploy failed, ask has a question](docs/images/digest.png)

The same news slides in along the bottom like a ticker, with the command and how long it ran. Click an item to go to its pane, or press `Alt+J` for the oldest one. The band stops under the pointer, and the cross clears it. The strip takes its room from the panes, so it never covers your prompt, and it is gone when there is no news.

## The header bar

The header bar is Pulse's own. It stays hidden until the pointer comes near the top edge, then slides over the terminal without moving a row. The line under it is a live heartbeat. This works on Wayland. On X11 you get the desktop's title bar.

Right-click for copy, paste, find, open link, copy last output, and to open or close a pane. In a program that uses the mouse, hold Shift. The menu follows your system language, English or Turkish.

## Try it

You need Linux, [Blood](https://github.com/anomalyco/blood) 0.0.28 and what its [`ui` package needs](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui), including `wgpu-native` v29 in `/usr/local`. Colour emoji also need cairo 1.18 and a colour emoji font.

```sh
blood test
blood build -o pulse-bin && ./pulse-bin

# The effects demo
blood build pulse.demo.main -o pulse-demo && ./pulse-demo
```

If the build cannot find `wgpu-native`, point `BLOOD_CC` at a script like this:

```sh
#!/bin/sh
exec /usr/bin/clang -DUI_LINUX_HAS_WGPU=1 -L/usr/local/lib -Wl,-rpath,/usr/local/lib "$@"
```

On Linux, Blood's `ui` package cannot drop the desktop's title bar, leave `Ctrl+Q` to the program, draw colour emoji or look for a font that has a missing character. Pulse builds against [a fork that adds these](https://github.com/dethrandir/blood/tree/pulse/client-side-frame).

## Docs

- [Spec](docs/SPEC.tr.md) (Turkish)
- [Benchmarks](bench/README.md): kitty, foot, Konsole and bterm

Blood is pre-alpha, so expect things to break between versions.

## License

[GPL-3.0](LICENSE)
