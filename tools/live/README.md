# Live harness

Runs a Pulse binary inside a hidden KWin session with a fake keyboard and mouse,
on a private D-Bus, so nothing reaches the desktop you are working on.

```sh
blood build -o pulse-new
tools/live/run.sh <name> ./pulse-new tools/live/scenarios/split.sh
```

`<name>` (A-Z a-z 0-9 `_` `-`, up to 32) keeps runs apart: runs with different
names can go at the same time, a second run of a live name is refused.

## Requirements

`kwin_wayland`, `dbus-run-session`, `kdotool`, `spectacle`, `zsh`,
`wayland-scanner`, a C compiler with the `libwayland-client` headers, and
`/usr/bin/python3` with Pillow (contact sheet) and, for `notifyd`, PyGObject with
GTK 4.

## Output

Everything lands in `${XDG_CACHE_HOME:-~/.cache}/pulse-live/<name>/`, emptied at
the start of each run: `shot-<N>.png`, `sheet.png`, `pulse.log`, `kwin.log`,
`session.log`, `notify.log`, `xdg-open.log`. `$PT_OUT` is that directory.

The sockets and the temporary HOME live in `/run/user/<uid>/pt-<name>` and are
removed at the end. HOME is there to keep the user name out of screenshots.

## Scenarios

A bash file that defines `main()`, and optionally `setup()`, which runs before
Pulse starts. Pulse is already focused when `main` begins.

| Helper | Does |
| --- | --- |
| `run "cmd"` | type a line and press Enter |
| `text "abc"` | type without Enter |
| `enter`, `key CODE...` | press keys |
| `alt CODE`, `altsh CODE`, `ctrl CODE`, `ctrlsh CODE` | chords |
| `move X Y`, `click X Y`, `rclick X Y`, `drag X1 Y1 X2 Y2` | pointer, relative to the window |
| `win` | refresh `WX WY WW WH`, the window geometry |
| `shot N` | screenshot of the hidden screen |
| `cpu LABEL` | CPU ticks Pulse used over 2 s |
| `pid`, `alive`, `kids` | Pulse's pid, whether it runs, its child count (one per pane) |
| `config <<'E' ... E` | write `pulse.toml`; a running Pulse reloads it |
| `opened` | what was passed to the stub `xdg-open` |
| `notifyd` | start the fake notification service |
| `notif show`, `notif click` | open another window to take the focus, click the newest notification |
| `"$PT_BIN" notify "text"` | what a program outside any pane would send |

`$F` is the raw input tool, for timing that the helpers do not give; its commands
are listed at the top of `fake.c`, for example
`$F m 500 300 s 100 R r s 800 &` then `shot menu`.

The whole run is killed after `PT_TIMEOUT` seconds (45).
Other settings: `PT_ARGS` (Pulse arguments, split on spaces), `PT_LANG`
(`C.UTF-8`), `PT_WIDTH`/`PT_HEIGHT` (1280x800),
`PT_OUTPUTS` (displays side by side, 1), `PT_PATH` (appended to the
session's `PATH`), `PT_CC`, `PULSE_LIVE_OUT` (other output root).

## Key codes

The session forces the US layout, so `text` types what it says. `key` and the
chords take evdev codes, which name a physical key, not a letter:

| Keys | Codes |
| --- | --- |
| q w e r t y u i o p | 16-25 |
| a s d f g h j k l | 30-38 |
| z x c v b n m | 44-50 |
| 1-9, 0 | 2-11 |
| Esc, Tab, Enter, Space | 1, 15, 28, 57 |
| Ctrl, left Shift, left Alt | 29, 42, 56 |
| Up, Left, Right, Down | 103, 105, 106, 108 |
| F11 | 87 |

A display's refresh rate is set from a scenario with
`QT_QPA_PLATFORM=wayland kscreen-doctor output.N.addCustomMode.W.H.200000.reduced` and then
`output.N.mode.WxH@200`. `PULSE_FRAMES=1` makes Pulse print how many frames it drew each second.
