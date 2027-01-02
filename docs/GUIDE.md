# Pulse guide

Everything Pulse does, in detail. The short version is in the [README](../README.md).

## Cheat sheet

| To do this | Press | Or with the mouse |
|---|---|---|
| Open a pane | `Alt+Q` | Right-click, New pane |
| Close a pane | `Alt+Shift+Q`, or type `exit` | Right-click, Close pane |
| Close the window | `Alt+F4` (the desktop's key), or `exit` in the last pane | The cross in the header bar |
| Go to a pane | `Alt+arrows` | Click it |
| Swap two panes | `Alt+Shift+arrows` | `Alt` and drag |
| Resize panes | | Drag the gap, or `Alt` and right-drag |
| Show one pane alone | `Alt+Z`, again to go back | |
| Go to a workspace, or start one | `Alt+1` to `Alt+9` | Click a tab or `+` |
| Take the pane to a workspace | `Alt+Shift+1` to `Alt+Shift+9` | |
| Go to the news | `Alt+J` | Click it |
| Copy, paste | `Ctrl+C` with a selection, `Ctrl+V` | Right-click |
| Undo at the prompt, suspend a program | `Ctrl+Z` | |
| Bring a suspended program back | `Ctrl+Shift+Z` | Click Bring back |
| Find | `Ctrl+Shift+F` | Right-click, Find |
| Jump to the command before or after | `Ctrl+Shift+Up`, `Ctrl+Shift+Down` | |
| Open a link | | `Ctrl` and click |
| Clear the screen | `Ctrl+L` | |
| Change the settings | `Ctrl+,` | Right-click, Settings |
| Show or hide the drop-down | `F12`, or `pulse toggle` | |
| Keep the drop-down open | `Ctrl+Shift+P`, in the drop-down | The pin in its header bar |

`exit` plays the same effects as the keys: a pane folds up, and the last one takes the window with it. When a workspace closes with its only pane, the next one appears behind it.

## Panes and tabs

![Three panes in one workspace, with a second workspace in the header bar](images/panes.png)

A new pane takes half of the focused one, along its longer side, in the style of Hyprland. It starts in the same folder. Every workspace is a tab in the header bar. The cross on a tab closes the workspace with everything in it. A workspace that you leave without typing anything closes by itself, unless a program runs there. This needs zsh or bash, which report their prompt to Pulse.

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

![A finished job, a failed one and one that waits for an answer, each on its tab](images/news.png)

| In another tab | Its tab |
|---|---|
| A long command finished | Beats twice, then stays dim red |
| A command failed | Shakes, then shows `!` |
| A program rang the bell or sent a notification | Breathes |
| A command is running | Shows a grey dot |

The bar comes in for a moment to show the news. After that a short red line stays at the top edge. Opening the tab clears it.

![The news strip under a full terminal: make finished, deploy failed, ask has a question](images/digest.png)

The same news slides in along the bottom like a ticker, with the command and how long it ran. Click an item to go to its pane, or press `Alt+J` for the oldest one. The band stops under the pointer, and the cross clears it. The strip takes its room from the panes, so it never covers your prompt, and it is gone when there is no news.

When another window has the keyboard, the same news comes as a desktop notification. Click it and Pulse comes forward with the right pane open. Questions stay up until you come back, and everything goes away once you do. On Linux this needs `notify-send`. On macOS it uses system notifications when run from `Pulse.app`.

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

Over SSH, where the socket is out of reach, the escape code [OSC 7501](SPEC.tr.md) does the same: `printf '\e]7501;state=blocked\a'`.

Each window listens on its own Unix socket in `$XDG_RUNTIME_DIR/pulse-terminal`, which only your user can open. Callers can report. They cannot type into a pane, run a command or read the screen.

## Ctrl+Z

- **At the shell prompt** it undoes your last edit of the command line.
- **While a program runs** it goes to the program as usual. If that suspends it, a **Bring back** button appears in the pane. Click it, or press `Ctrl+Shift+Z`, and Pulse types `fg` for you.

The button only types into an empty command line. With text there it is dimmed and does nothing. It also stays dimmed after a key the shell does not answer, until the shell writes again. It goes away when a command runs. In vi command mode the first try may only return to insert mode, and the second brings the program back. This needs zsh or bash, and in other shells `Ctrl+Z` is passed on untouched. In zsh's vi mode Pulse also binds undo to `Ctrl+_` when nothing else uses that key.

## Pasting several lines

A program with bracketed paste, such as a current zsh or bash, holds pasted text until you press Enter, so Pulse pastes at once. Without it every line break would run a command. Then Pulse asks first: it shows the number of lines and the first four. `Enter` or **Paste** sends them, `Esc` or **Cancel** drops them. Until you answer, typing goes nowhere.

A line break at the very end is dropped, so a copied single line does not run by itself. Pasted text can never end bracketed paste on its own.

## Settings

Right-click and choose Settings, or press `Ctrl+,`. A panel opens inside the window, over the terminal; programs keep running behind it, and nothing you type reaches them until it closes. It has every setting, in four parts: General, Effects, Keys and Drop-down. Use the mouse, or `Tab`, the arrows, `Enter` and `Space`; `Esc` or `Ctrl+,` closes it. To give a key, click it and press the new one (`Esc` cancels). A key that another Pulse key already has is marked.

The panel has no settings of its own. Each change is written to `~/.config/pulse-terminal/pulse.toml` and applied at once, in every running Pulse. Only the line concerned changes: your comments, order and spacing stay. A setting put back to its default is turned into a comment (`#border = true`), and that line is used again next time. Where the panel cannot change the file safely, for example because it is not valid TOML, it writes nothing and says why.

**Open the text file**, in the panel, writes the file with every setting explained if there is none and opens it in your editor. If the file is from an older version, the settings it lacks are added, switched off; your own lines stay as they are. Changes apply as soon as you save.

```toml
notifications = false        # no desktop notifications
reduced_motion = true        # still marks instead of sliding, shaking and beating
always_show_bar = true       # the header bar stays in view
heart_rate = 10              # beats a minute under it, 50 by default, 0 for a still line
border = false               # no thin line around the window
font = "Hack"
font_size = 12.5
max_fps = 100               # 0 (default) follows the display

[keys]
new_pane = "ctrl+shift+t"
zoom = ""                    # turned off
workspace = "super"          # held together with 1 to 9

[effects]
clear = "ash"                # "drip" (default), "wipe", "ash" or "none"
close_pane = "tv"
close_window = "none"        # "flatline" is the default
open_window = "tv"           # "heartbeat" (default), "tv" or "none"

[effects.commands]           # none until you write one
"git push" = "launch"
"rm -rf *" = "burn"
```

Pulse draws as often as the display the window is on refreshes, also after you move it to another one. `max_fps` (10 to 1000) lowers that, for example to save power. Keys, clicks and their echo do not wait for the limit, and effects last as long at any rate.

The other keys are `close_pane`, `latest_news`, `bring_back`, `pin`, `settings` (`"ctrl+,"`), `focus` and `move` (with the arrows) and `send` (with 1 to 9). A terminal has no code of its own for `Ctrl+,`, so shells do not use it; if a program of yours does, give `settings` another key or `""`. A mistake shows up on the strip at the bottom with its line number, and the old value stays in use.

## Effects

Something that disappears leaves a copy of itself that plays for 0.3 to 0.4 seconds. The real screen changes at once, and what you type shows right away.

| Name | What it does | Default for |
|---|---|---|
| `drip` | the text turns red and runs down | `clear` |
| `wipe` | a red line sweeps it away | |
| `ash` | the letters scatter | |
| `tv` | folds to a line, then a point, while the neighbours move in | `close_pane` |
| `flatline` | the heartbeat line goes flat and the window goes dark | `close_window` |

A new window opens with an effect of its own, `open_window`: `heartbeat` runs one beat across the dark, then the line parts and the terminal comes into view; `tv` warms up from a point like an old screen. It takes half a second. The shell starts behind it, and the first key or click ends it at once.

`clear` plays only when you clear the screen at the shell: the `clear` or `reset` command, or Ctrl+L at the prompt (zsh and bash). Programs that clear to redraw themselves, such as editors, pagers and agents, never set it off. An alias such as `c=clear` is not recognised.

### Your own effects

Write `~/.config/pulse-terminal/effects/<name>.toml` and use `<name>` wherever a preset goes. It is the same model the presets are made of: a duration, which cells start first, where they go, how they fade and change colour, and an optional bright line. Nothing in it runs code. Start from the commented example, [effects/bleed.toml](effects/bleed.toml). Saving applies it at once. Numbers out of range are brought into it, a time is at most 1 second (0.4 for closing the window), a file at most 4 KB, and a mistake shows on the bottom strip with its line number while the effect stays as it was. A name is letters, digits, `-` and `_`; a preset's name always means the preset.

`[effects.commands]` plays an effect when a command **succeeds**. A pattern matches the command's words from the start, and `*` stands for any letters in a word (`*` alone is any one word). If several patterns fit, the one with the most words wins, then the one with the most letters; `"none"` carves out an exception. `launch` lifts a copy of the command and its output off the screen, `burn` burns it away. The real text stays. A failed command keeps the glitch.

With `reduced_motion` no effect plays, a failed command gets a red bar beside it, a finished one a still red edge, and news stands in place instead of sliding.

## Header bar and menu

The header bar is Pulse's own. It stays hidden until the pointer comes near the top edge, then slides over the terminal without moving a row. The line under it is a live heartbeat; `heart_rate` (0 to 120) sets how often it beats. With `always_show_bar = true` it stays, and the terminal begins below it. This works on Wayland. On X11 you get the desktop's title bar.

A thin border surrounds windows and the drop-down: red while the window has the keyboard, grey otherwise. A maximized window has none. `border = false` turns it off.

Right-click for copy, paste, find, open link, copy last output, and to open or close a pane. In a program that uses the mouse, hold Shift. The menu follows your system language, English or Turkish.

## Drop-down terminal

A terminal that comes down from the top of the screen and goes away again, in the manner of Yakuake. It is a Pulse of its own: your normal windows do not know about it.

```sh
pulse toggle                 # show or hide it; starts it if it is not running
pulse --drop-down            # start it, or show the one that runs
pulse --drop-down --hidden   # start it without showing it, as the login start does
```

There is one per session, however often you ask. It appears on the screen you are working on, as wide and as tall as the settings say, and takes the keyboard at once; you can type while it is still on its way down. Hidden, it keeps its workspaces, panes and programs, goes on reading their output and draws nothing.

| What you do | What happens |
|---|---|
| `F12` or `pulse toggle` | It shows or hides. Again during the animation turns it round |
| Click another window | It hides, unless it is pinned |
| Pin it: the pin in the header bar, or `Ctrl+Shift+P` | It stays until you toggle it. Remembered until the program ends |
| The cross in the header bar | It hides. Nothing closes |
| `exit` or `Alt+Shift+Q` in the last pane | It hides; the next time there is a fresh shell |

The header bar stays hidden until the pointer comes near the top edge, as in a window; `always_show_bar` keeps it in view. There is nothing to move, maximize or resize with the mouse, and `F11` does nothing there. Pane and workspace keys work as usual.

```toml
[drop_down]
enabled = true     # false: no start at login, and `pulse toggle` only says that it is off
tray = true        # Linux: show a system tray icon for the drop-down
width = 90         # percent of the screen, 30 to 100
height = 50        # percent of the screen, 20 to 100

[keys]
pin = "ctrl+shift+p"
```

**Tray icon (Linux).** Only the drop-down process shows a tray icon (normal windows do not). It uses StatusNotifierItem and `com.canonical.dbusmenu` over the session D-Bus socket directly, with no extra library dependency, and registers again when the tray host restarts. If D-Bus or a tray host is absent, Pulse keeps working without one. Left-click shows or hides the drop-down; right-click opens a menu with **Show/Hide**, **New window**, **Settings**, **Pause shortcut** (showing your configured key when known), and **Quit**.

- **Pause shortcut** keeps your shells running and releases the KDE shortcut in `kglobalaccel` in memory so `F12` (or your custom key) reaches fullscreen apps and games. The tray icon turns grey with a small pause mark. Uncheck it to take the key back.
- **Quit** ends the drop-down and releases the KDE shortcut so pressing `F12` does not start Pulse again and reaches your game. If a program is running, Pulse shows the drop-down with its usual close warning first.
- **Coming back after Quit:** run `pulse toggle`, use the **Drop-down terminal** right-click action on Pulse's application menu entry, or log out and back in. Because `kglobalshortcutsrc` is never edited, the key also comes back at the next login after a crash or power loss (even if you installed with `--no-autostart`).

Set `tray = false` under `[drop_down]` (or toggle it in **Settings > Drop-down**) to hide the icon live. Turning it off unpauses the shortcut if it was paused.

A new size takes effect the next time it shows. An open settings panel is still there when a hidden drop-down comes back; opening the text file closes it. Turning it off does not end one that is already running; that one still answers until you log out. The same goes for an upgrade: the running one keeps the old version.

**The key.** `install.sh` asks KDE Plasma for `F12` and starts the drop-down hidden at login (`--no-autostart` leaves that out). If `F12` already belongs to another program, Pulse does not take it: free it in System Settings under Keyboard, Shortcuts and run `install.sh` again, or add the command `~/.local/bin/pulse toggle` there with a key of your choice. On other desktops, bind that command yourself.

On Linux, it needs Wayland with the layer-shell protocol, which KDE Plasma, Sway and Hyprland have and GNOME does not. Without it Pulse says so and opens nothing. On macOS (beta), it uses a floating panel with a global shortcut (default ``Ctrl+` ``, configured with `[drop_down] hotkey`) and optional login start managed through `pulse --autostart on|off|status` or the settings panel.

## Narrowing a pane

With zsh, the prompt stays whole when a pane gets narrower or wider: Pulse blanks it and zsh draws it again. Bash repaints only the last line of its prompt, so Pulse leaves a bash prompt to wrap like other text.

## Pictures

Pictures work through the kitty graphics protocol, so `kitten icat` and `chafa -f kitty` draw right in the pane. A picture scrolls with the text, is cut at its pane's edge and goes away on `clear`. A program may send the picture itself or name a file, a temporary file or shared memory. Only regular files are read, never from `/proc`, `/sys` or `/dev`. A temporary file is deleted afterwards only if it has `tty-graphics-protocol` in its name, and shared memory is always deleted once read, as the protocol asks. As in kitty, this works for any program that prints to the pane, also one at the far end of `ssh`: it can make a local file appear on your screen, but it cannot read it back. A program that does not know Pulse may need to be told, as with `-f kitty`.
