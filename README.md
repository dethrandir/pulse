# Pulse

A terminal with a heartbeat, for Linux on Wayland and macOS (beta). Written in [Blood](https://blood-lang.org).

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

![The drop-down over another window](docs/images/drop-down.png)

Press `F12` and a terminal comes down from the top of the screen you are on, like Yakuake or a game console. Press it again and it slides back. Its programs keep running while it is away. It leaves when you click elsewhere, unless you pin it. This needs a compositor with layer-shell, such as KDE Plasma, and the key is set up for KDE; elsewhere, bind `pulse toggle` to a key yourself. [More in the guide](docs/GUIDE.md#drop-down-terminal).

## Keys to start with

| Key | What it does |
|---|---|
| `Alt+Q` / `Alt+Shift+Q` | Open / close a pane, `exit` closes it too |
| `Alt+F4` | Close the window |
| `Alt+arrows` | Go to a pane |
| `Alt+Z` | Show one pane alone |
| `Alt+1` to `Alt+9` | Go to a workspace |
| `Alt+J` | Go to the pane the news came from |
| `Ctrl+,` | Settings |

Move the pointer to the top edge for the header bar. Press `Ctrl+,`, or right-click and choose Settings, to change keys, font and effects in a panel or in [the text file](docs/GUIDE.md#settings) behind it. The [cheat sheet](docs/GUIDE.md#cheat-sheet) has every key.

## Speed

| | Pulse | kitty | foot | Konsole |
|---|---:|---:|---:|---:|
| Key press to screen | 1.9 ms | 4.4 ms | 2.1 ms | 11.6 ms |
| Print 20 MB | 158 ms | 177 ms | 164 ms | 424 ms |
| Launch to first text | 222 ms | 184 ms | 36 ms | 144 ms |
| Memory | 62 MB | 53 MB | 6 MB | 23 MB |

Medians from one machine, in a hidden KWin session, with default settings. Launch time and memory are where Pulse is behind. [How we measured](bench/README.md).

## Install

### macOS (beta)

You need Apple Silicon (`arm64`) and macOS 15 or later; there is no Intel build. The macOS build is a beta. So far it has only run on test machines, and until the first beta package is published the line below says that there is none yet.

```sh
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh
```

This downloads the newest release package (prereleases included), checks its SHA-256, installs `Pulse.app` into `/Applications` (or `~/Applications` if `/Applications` is not writable without `sudo`), and adds a `~/.local/bin/pulse` launcher for it. It never uses `sudo`. If `~/.local/bin` is not in your `PATH`, it prints the line to add without editing your shell files.

To install a package file you already have:

```sh
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh -s -- --archive /path/to/pulse-macos-arm64.tar.gz
```

To remove Pulse and keep your settings in `~/.config/pulse-terminal`:

```sh
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh -s -- --uninstall
```

If you download `pulse-macos-arm64.tar.gz` in a browser instead of using `curl`, macOS blocks the first launch because the app is ad-hoc signed and not notarized. Try to open Pulse once and dismiss the warning dialog (**Done** or **OK**), then open **Apple menu > System Settings > Privacy & Security**, scroll to **Security**, click **Open Anyway**, and enter your password. (Control-click > Open was removed in macOS 15.)

| Key | What it does |
|---|---|
| `Cmd+D` / `Cmd+W` | Open / close a pane |
| `Cmd+Shift+Enter` | Show one pane alone |
| `Cmd+Option+arrows` | Go to a pane |
| `Ctrl+Cmd+arrows` | Move a pane |
| `Cmd+1` to `Cmd+9` | Go to a workspace |
| `Ctrl+Cmd+1` to `Ctrl+Cmd+9` | Send the pane to a workspace |
| `Cmd+J` | Go to the pane the news came from |
| `Cmd+,` | Settings |
| `Cmd+C` / `Cmd+V` | Copy / paste |
| `Cmd+N` / `Cmd+Q` | New window / quit |
| `Ctrl+Shift+Z` | Bring back a suspended program |
| ``Ctrl+` `` | Show or hide the drop-down (physical key below `Esc`) |
| `Cmd+Shift+P` | Pin the drop-down |

Option types characters as usual; set `option_as_alt = "left"`, `"right"`, or `"both"` if you want Option as Alt. Login start for the drop-down is in **Settings > Drop-down** (or `pulse --autostart on|off|status`).

Not there yet on macOS:
- Each window has its own Dock icon.
- Common prompt symbols are bundled in **Pulse Symbols** (Powerline, Powerline Extra, Octicons, Font Awesome Free, Devicons, Codicons, Material Design Icons, Weather Icons, Seti-UI, Pomicons, and Progress Indicators). Distro and OS brand logos from Font Logos (`U+F300..U+F385`) are left out because their licensing is unclear; install a Nerd Font if you need them.
- macOS may ask for permission the first time your shell reads Desktop or Documents; that is expected.
- For manual testing on a Mac, see [docs/mac-beta.md](docs/mac-beta.md).

### Linux

Until the first Linux package is published, the line below says that there is none yet.

```sh
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh
```

This downloads the newest `x86_64` or `aarch64` package (prereleases included), checks its SHA-256, checks your glibc and system libraries, and installs Pulse for your user with no `sudo`. It works with `curl` or `wget`, and with `| sh` or `| bash`. It bundles `wgpu-native` beside the binary (found via `$ORIGIN`, never `LD_LIBRARY_PATH`) and uses your system fonts, fontconfig, and GPU drivers.

You get `~/.local/bin/pulse`, `~/.local/lib/pulse-terminal/libwgpu_native.so`, license texts in `~/.local/share/pulse-terminal/licenses`, an entry in the application menu, `F12` for the drop-down in KDE, and a hidden start of it at login. If another program, such as Yakuake, already has `F12`, the key stays with it and the script says so.

Run the same line again to upgrade; open windows and the drop-down keep the old version until you close them or log in again. Common options:

```sh
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh -s -- --no-autostart
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh -s -- --archive /path/to/pulse-linux-x86_64.tar.gz
curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | sh -s -- --uninstall
```

Uninstall removes what the script installed and keeps your settings in `~/.config/pulse-terminal`.

You need a 64-bit Linux desktop (`x86_64` or `aarch64`), glibc 2.34 or newer, a Vulkan loader and GPU driver, and the usual desktop libraries (`wayland-client`, `xkbcommon`, `cairo`, `xcb`, `xcb-randr`, `harfbuzz`, `fontconfig`, `freetype`). If a library is missing, the installer stops before installing and names the package for your distro. Colour emoji also need cairo 1.18 and a colour emoji font. The shell features need zsh or bash. On X11 you get the desktop's title bar instead of the header bar.

The Linux package is tested in CI containers on Ubuntu 22.04, Ubuntu 24.04 (`x86_64` and `aarch64`), Debian 12, Debian 13, Fedora 43, and Arch Linux.

#### Build from source

To build Pulse yourself, you need Linux, [Blood](https://github.com/anomalyco/blood) 0.0.28 and what its [`ui` package needs](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui), including `wgpu-native` v29 in `/usr/local`.

```sh
git clone https://github.com/dethrandir/pulse && cd pulse
./install.sh                  # for your user, no root
./install.sh --no-autostart   # the drop-down starts on the first F12, not at login
./install.sh --uninstall      # removes it, keeps your settings
```

If the build cannot find `wgpu-native`, point `BLOOD_CC` at a script like this:

```sh
#!/bin/sh
exec /usr/bin/clang -DUI_LINUX_HAS_WGPU=1 -L/usr/local/lib -Wl,-rpath,/usr/local/lib "$@"
```

## Working on it

```sh
blood test
blood build -o pulse-bin && ./pulse-bin
```

[tools/live](tools/live/README.md) runs a build in a hidden desktop with a fake keyboard and mouse, and takes screenshots. The [spec](docs/SPEC.tr.md) is in Turkish.

Pulse builds against [a fork of Blood](https://github.com/dethrandir/blood/tree/pulse/client-side-frame) with patches for the window frame, emoji, fonts, pictures and prompts. Blood is pre-alpha, so expect things to break between versions.

## License

[GPL-3.0](LICENSE)
