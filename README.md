# Pulse

A terminal with a heartbeat, for Linux on Wayland. Written in [Blood](https://blood-lang.org).

![Typing clear turns the text on screen blood red and makes it run down](docs/images/drip.gif)

That is `clear`. The screen underneath is already empty and takes your typing while the old text runs off.

## What it feels like

A failed command tears its own text for 0.3 seconds. A command that ran longer than ten seconds ends with a heartbeat around the window. If you were in another tab, that tab shakes, beats or breathes until you look.

![A failed command tears the terminal text into red and cyan for a moment](docs/images/glitch.png)

Close a pane and it folds up like an old TV. Close the window and the heartbeat goes flat.

| Closing a pane | Closing the window |
|---|---|
| ![The pane folds to a bright line, then a point](docs/images/tv.gif) | ![The heartbeat line goes flat and the window goes dark](docs/images/flatline.gif) |

Nothing here delays a key or moves your real text, and an idle window draws nothing. `reduced_motion = true` replaces all of it with still marks.

## What it does

- `Ctrl+C` copies when text is selected and interrupts when it is not. `Ctrl+V` pastes, and asks first if the lines would run by themselves.
- `Ctrl+Z` undoes at the prompt. In a program it suspends, and a button brings the program back.
- Panes tile themselves in the style of Hyprland, in nine workspaces. Each one works with the keyboard and the mouse.
- Right-click for copy, paste, find, open link and copy last output.
- Codex, Claude Code, OpenCode and Antigravity CLI report to their tab when they finish, fail or need you, with no setup. Your scripts can do the same with `pulse notify`.
- News reaches you as a desktop notification while you are in another window.
- Pictures (kitty graphics protocol), colour emoji and exact colours on true black.
- You can write [your own effects](docs/GUIDE.md#your-own-effects) and give one to any command: `"git push" = "launch"`.

![Three panes in one workspace, with a second workspace in the header bar](docs/images/panes.png)

## Drop-down terminal

![A heartbeat crosses the top edge and pulls the terminal down](docs/images/drop-down.png)

Press `F12` and a terminal comes down from the top of the screen you are on, like Yakuake or a game console: a heartbeat beats across the edge and pulls it down. Press it again and it goes back into the line. Its programs keep running while it is away. It leaves when you click elsewhere, unless you pin it. This needs a compositor with layer-shell, such as KDE Plasma, and the key is set up for KDE; elsewhere, bind `pulse toggle` to a key yourself. [More in the guide](docs/GUIDE.md#drop-down-terminal).

## Keys to start with

| Key | What it does |
|---|---|
| `Alt+Q` / `Alt+Shift+Q` | Open / close a pane, `exit` closes it too |
| `Alt+F4` | Close the window |
| `Alt+arrows` | Go to a pane |
| `Alt+Z` | Show one pane alone |
| `Alt+1` to `Alt+9` | Go to a workspace |
| `Alt+J` | Go to the pane the news came from |

Move the pointer to the top edge for the header bar. Right-click and choose Settings to change keys, font and effects; changes apply when you save. The [cheat sheet](docs/GUIDE.md#cheat-sheet) has every key.

## Speed

| | Pulse | kitty | foot | Konsole |
|---|---:|---:|---:|---:|
| Key press to screen | 1.9 ms | 4.4 ms | 2.1 ms | 11.6 ms |
| Print 20 MB | 158 ms | 177 ms | 164 ms | 424 ms |
| Launch to first text | 222 ms | 184 ms | 36 ms | 144 ms |
| Memory | 62 MB | 53 MB | 6 MB | 23 MB |

Medians from one machine, in a hidden KWin session, with default settings. Launch time and memory are where Pulse is behind. [How we measured](bench/README.md).

## Install

Pulse is young and has no ready-made package yet, so you build it. You need Linux, [Blood](https://github.com/anomalyco/blood) 0.0.28 and what its [`ui` package needs](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui), including `wgpu-native` v29 in `/usr/local`. Colour emoji also need cairo 1.18 and a colour emoji font.

```sh
git clone https://github.com/dethrandir/pulse && cd pulse
./install.sh               # for your user, no root
./install.sh --no-autostart   # the drop-down starts on the first F12, not at login
./install.sh --uninstall   # removes it, keeps your settings
```

You get `~/.local/bin/pulse`, an entry in the application menu, `F12` for the drop-down in KDE and a hidden start of it at login. If another program, such as Yakuake, already has `F12`, the key stays with it and the script says so. Run `./install.sh` again to upgrade; open windows keep the old version until you close them.

If the build cannot find `wgpu-native`, point `BLOOD_CC` at a script like this:

```sh
#!/bin/sh
exec /usr/bin/clang -DUI_LINUX_HAS_WGPU=1 -L/usr/local/lib -Wl,-rpath,/usr/local/lib "$@"
```

The shell features need zsh or bash. On X11 you get the desktop's title bar instead of the header bar.

## Working on it

```sh
blood test
blood build -o pulse-bin && ./pulse-bin
```

[tools/live](tools/live/README.md) runs a build in a hidden desktop with a fake keyboard and mouse, and takes screenshots. The [spec](docs/SPEC.tr.md) is in Turkish.

Pulse builds against [a fork of Blood](https://github.com/dethrandir/blood/tree/pulse/client-side-frame) with patches for the window frame, emoji, fonts, pictures and prompts. Blood is pre-alpha, so expect things to break between versions.

## License

[GPL-3.0](LICENSE)
