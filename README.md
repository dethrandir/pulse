# Pulse

A terminal emulator with a heartbeat, written in [Blood](https://blood-lang.org).

![A failed command tears the terminal text into red and cyan for a moment](docs/images/glitch.png)

> **Very early.** Pulse runs your shell in one window, with its own header bar. Failed commands glitch and long ones beat, in zsh and bash. There are no tabs or tiling yet.

![The header bar: a heartbeat line under the window title](docs/images/bar.png)

## The idea

kitty's looks with Konsole's comfort: a true black background and exact colors, but also a right-click menu and a `Ctrl+C` that copies when something is selected.

Pulse also tells you what happened without a popup:

- **A command failed:** its text glitches for 0.3 seconds. The real text never moves.
- **A long command finished:** the border beats like a heart. Long means ten seconds.
- **You were in another tab:** the news slides by on a thin line at the bottom.

New panes will tile on their own, in the style of Hyprland.

The header bar is Pulse's own. It stays hidden until the pointer comes near the top edge, then slides over the terminal without moving a row. The line under it is a live heartbeat. This works on Wayland. On X11 you get the desktop's title bar.

Right-click for copy, paste, find, open link and copy last output. In a program that uses the mouse, hold Shift. The menu follows your system language, English or Turkish.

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

On Linux, Blood's `ui` package cannot drop the desktop's title bar, draw colour emoji or look for a font that has a missing character. Pulse builds against [a fork that adds these](https://github.com/dethrandir/blood/tree/pulse/client-side-frame).

## Docs

- [Spec](docs/SPEC.tr.md) (Turkish)
- [Benchmarks](bench/README.md): kitty, foot, Konsole and bterm

Blood is pre-alpha, so expect things to break between versions.

## License

[GPL-3.0](LICENSE)
