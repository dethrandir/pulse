# Pulse

A terminal emulator with a heartbeat, written in [Blood](https://blood-lang.org).

![A failed command tears the terminal text into red and cyan for a moment](docs/images/glitch.png)

> **There is no terminal here yet.** This repo has the spec, a baseline benchmark and a playable demo of the feedback effects.

## The idea

kitty's looks with Konsole's comfort: a true black background and exact colors, but also a right-click menu and a `Ctrl+C` that copies when something is selected.

Pulse also tells you what happened without a popup:

- **A command failed:** its text glitches for 0.2 seconds. The real text never moves.
- **A long command finished:** the border beats like a heart.
- **You were in another tab:** the news slides by on a thin line at the bottom.

New panes tile on their own, in the style of Hyprland.

## Try the demo

You need Linux, [Blood](https://github.com/anomalyco/blood) 0.0.28 and what its [`ui` package needs](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui), including `wgpu-native` v29 in `/usr/local`.

```sh
blood test
blood build -o pulse-demo && ./pulse-demo
```

If the build cannot find `wgpu-native`, point `BLOOD_CC` at a script like this:

```sh
#!/bin/sh
exec /usr/bin/clang -DUI_LINUX_HAS_WGPU=1 -L/usr/local/lib -Wl,-rpath,/usr/local/lib "$@"
```

## Docs

- [Spec](docs/SPEC.tr.md) (Turkish)
- [Benchmarks](bench/README.md): kitty, foot, Konsole and bterm

Blood is pre-alpha, so expect things to break between versions.

## License

[GPL-3.0](LICENSE)
