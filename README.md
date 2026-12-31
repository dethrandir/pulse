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

These are the defaults, and the [settings](#settings) can change them. `Alt+B`, `Alt+F`, `Alt+C` and `Alt+Enter` reach your shell unless you give them a job.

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

When another window has the keyboard, the same news comes as a desktop notification. Click it and Pulse comes forward with the right pane open. Questions stay up until you come back, and everything goes away once you do. This needs `notify-send`.

### Telling Pulse something

Programs and scripts can use the same tabs and band. `pulse` is on the path in every Pulse pane:

```sh
pulse notify "Backup finished"
pulse status working
pulse status waiting "Approve the plan?"
pulse status done            # or: failed, clear
pulse watch                  # every event from every window, one line of JSON each
```

`working` keeps the tab's running mark on, `waiting` makes a hidden tab breathe until you look, and `done` and `failed` beat or shake like a finished command. `notify` also works from outside Pulse and then shows in every window.

`pulse watch` is for bars, scripts and window managers:

```json
{"event":"waiting","window":4242,"pane":1,"workspace":2,"text":"Approve the plan?","ms":0}
```

The events are `working`, `waiting`, `done`, `failed`, `clear`, `message` and `seen`. Ordinary commands that end in `done` or `failed` are in there too, with their running time in `ms`.

Codex, Claude Code, OpenCode and Antigravity CLI need no setup: they report their own state. You hear from them when they finish, fail or need you, such as for an approval or an answer. The tools they call along the way stay silent.

Over SSH, where the socket is out of reach, the escape code [OSC 7501](docs/SPEC.tr.md) does the same: `printf '\e]7501;state=blocked\a'`.

Each window listens on its own Unix socket in `$XDG_RUNTIME_DIR/pulse-terminal`, which only your user can open. Callers can report. They cannot type into a pane, run a command or read the screen.

## Ctrl+Z

- **At the shell prompt** it undoes your last edit of the command line.
- **While a program runs** it goes to the program as usual. If that suspends it, a **Bring back** button appears in the pane. Click it, or press `Ctrl+Shift+Z`, and Pulse types `fg` for you.

The button only types into an empty command line. With text there it is dimmed and does nothing. It also stays dimmed after a key the shell does not answer, until the shell writes again. It goes away when a command runs. In vi command mode the first try may only return to insert mode, and the second brings the program back. This needs zsh or bash, and in other shells `Ctrl+Z` is passed on untouched. In zsh's vi mode Pulse also binds undo to `Ctrl+_` when nothing else uses that key.

## Pasting several lines

A program with bracketed paste, such as a current zsh or bash, holds pasted text until you press Enter, so Pulse pastes at once. Without it every line break would run a command. Then Pulse asks first: it shows the number of lines and the first four. `Enter` or **Paste** sends them, `Esc` or **Cancel** drops them. Until you answer, typing goes nowhere.

A line break at the very end is dropped, so a copied single line does not run by itself. Pasted text can never end bracketed paste on its own.

## Settings

Right-click and choose Settings. Pulse writes `~/.config/pulse-terminal/pulse.toml` with every setting explained, and opens it in your editor. Changes apply as soon as you save.

```toml
notifications = false        # no desktop notifications
reduced_motion = true        # still marks instead of sliding, shaking and beating
font = "Hack"
font_size = 12.5

[keys]
new_pane = "ctrl+shift+t"
zoom = ""                    # turned off
workspace = "super"          # held together with 1 to 9

[effects]
clear = "ash"                # "drip" (default), "wipe", "ash" or "none"
close_pane = "tv"
close_window = "none"        # "flatline" is the default

[effects.commands]           # none until you write one
"git push" = "launch"
"rm -rf *" = "burn"
```

The other keys are `close_pane`, `latest_news`, `bring_back`, `focus` and `move` (with the arrows) and `send` (with 1 to 9). A mistake shows up on the strip at the bottom with its line number, and the old value stays in use.

## Effects

Something that disappears leaves a copy of itself that plays for 0.3 to 0.4 seconds. The real screen changes at once, and what you type shows right away.

| Name | What it does | Default for |
| --- | --- | --- |
| `drip` | the text turns red and runs down | `clear` |
| `wipe` | a red line sweeps it away | |
| `ash` | the letters scatter | |
| `tv` | folds to a line, then a point, while the neighbours move in | `close_pane` |
| `flatline` | the heartbeat line goes flat and the window goes dark | `close_window` |

`clear` plays only when you clear the screen at the shell: the `clear` or `reset` command, or Ctrl+L at the prompt (zsh and bash). Programs that clear to redraw themselves, such as editors, pagers and agents, never set it off. An alias such as `c=clear` is not recognised.

### Your own effects

Write `~/.config/pulse-terminal/effects/<name>.toml` and use `<name>` wherever a preset goes. It is the same model the presets are made of: a duration, which cells start first, where they go, how they fade and change colour, and an optional bright line. Nothing in it runs code. Start from the commented example, [docs/effects/bleed.toml](docs/effects/bleed.toml). Saving applies it at once. Numbers out of range are brought into it, a time is at most 1 second (0.4 for closing the window), a file at most 4 KB, and a mistake shows on the bottom strip with its line number while the effect stays as it was. A name is letters, digits, `-` and `_`; a preset's name always means the preset.

`[effects.commands]` plays an effect when a command **succeeds**. A pattern matches the command's words from the start, and `*` stands for any letters in a word (`*` alone is any one word). If several patterns fit, the one with the most words wins, then the one with the most letters; `"none"` carves out an exception. `launch` lifts a copy of the command and its output off the screen, `burn` burns it away. The real text stays. A failed command keeps the glitch.

With `reduced_motion` no effect plays, a failed command gets a red bar beside it, a finished one a still red edge, and news stands in place instead of sliding.

## The header bar

The header bar is Pulse's own. It stays hidden until the pointer comes near the top edge, then slides over the terminal without moving a row. The line under it is a live heartbeat. This works on Wayland. On X11 you get the desktop's title bar.

Right-click for copy, paste, find, open link, copy last output, and to open or close a pane. In a program that uses the mouse, hold Shift. The menu follows your system language, English or Turkish.

## Narrowing a pane

With zsh, the prompt stays whole when a pane gets narrower or wider: Pulse blanks it and zsh draws it again. Bash repaints only the last line of its prompt, so Pulse leaves a bash prompt to wrap like other text.

## Pictures

Pictures work through the kitty graphics protocol, so `kitten icat` and `chafa -f kitty` draw right in the pane. A picture scrolls with the text, is cut at its pane's edge and goes away on `clear`. A program may send the picture itself or name a file, a temporary file or shared memory. Only regular files are read, never from `/proc`, `/sys` or `/dev`. A temporary file is deleted afterwards only if it has `tty-graphics-protocol` in its name, and shared memory is always deleted once read, as the protocol asks. As in kitty, this works for any program that prints to the pane, also one at the far end of `ssh`: it can make a local file appear on your screen, but it cannot read it back. A program that does not know Pulse may need to be told, as with `-f kitty`.

## Try it

You need Linux, [Blood](https://github.com/anomalyco/blood) 0.0.28 and what its [`ui` package needs](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui), including `wgpu-native` v29 in `/usr/local`. Colour emoji also need cairo 1.18 and a colour emoji font.

```sh
./install.sh               # build and install for your user, no root
./install.sh --uninstall   # remove it again, settings are kept
```

This puts the program at `~/.local/bin/pulse`, and adds Pulse to the application menu with its icon (under `$XDG_DATA_HOME`, by default `~/.local/share`). Run `./install.sh` again to upgrade, also while Pulse is open: the windows you have keep the old version until you close them. A file named `pulse` that the script did not put there is never overwritten. It needs `~/.local/bin` in your `PATH` for the `pulse` command outside Pulse; the menu entry works without it.

To work on Pulse without installing it:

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
