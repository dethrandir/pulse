# Measurements

`bench/measure.py` runs the terminals inside a hidden KWin session on a private D-Bus, so no window takes the focus.

```sh
blood build -o pulse-new       # or: bench/measure.py --pulse /path/to/pulse
bench/measure.py               # all parts, about eight minutes
bench/measure.py --part latency --only pulse,foot
```

It needs `kwin_wayland`, `dbus-run-session`, `kdotool`, `wayland-scanner`, a C compiler with the `libwayland-client` headers and `/usr/bin/python3` with PyGObject.

## Results, 31 December 2026

KWin 6.7.4 virtual output (1600x900), RTX 5070 Ti with driver 620.70, 24 threads. kitty 0.43.1, foot 1.25.0, Konsole 26.04.3, bterm, Pulse 0.0.1 (`blood build`, which is a release build). Every window 960x600, cursor blinking off, otherwise default settings and fonts.

Two full runs, one after the other, at load averages of 1.0 to 2.9. Where they differ, both numbers are given (first / second).

| | Pulse | kitty | foot | Konsole | bterm |
|---|---|---|---|---|---|
| key to screen, median (ms) | **1.9 / 1.8** | 4.3 | 2.0 / 2.1 | 11.5 | 10.2 / 10.0 |
| key to screen, p95 (ms) | **2.5 / 2.4** | 4.7 / 5.2 | 2.5 / 2.9 | 12.7 / 12.5 | 14.2 / 14.8 |
| launch to first output on screen (ms) | 278 / 281 | 176 / 177 | **33 / 34** | 133 / 137 | 289 |
| launch to shell running (ms) | 197 / 200 | 153 / 158 | **15 / 14** | 117 / 119 | 197 / 203 |
| `cat` of 20 MB (ms) | **130 / 135** | 168 / 159 | 151 / 144 | 368 / 385 | 131 / 132 |
| memory, PSS (MB) | 67 / 71 | 53 | **6** | 23 | 70 / 74 |
| idle CPU (% of one core) | 0.05 / 0.0 | 0.0 | 0.0 | 0.0 | 0.25 / 0.15 |

Key latency has 48 samples per terminal over 8 launches, first output 8 launches, the startup rows 7 launches after one cold one, idle two windows of 10 s. Terminals take turns in a random order.

**Load moves the tail, and sometimes the median.** Earlier runs of the same day, at loads of 6 to 30, gave foot medians from 2.1 to 4.2 ms and p95 up to 9.3 ms; Pulse 1.8 to 2.2 (p95 up to 5.0), kitty 4.4 to 4.5 (p95 up to 8.6). Differences of a millisecond or two between terminals mean little unless the machine is quiet.

## What the numbers mean

**Key to screen** starts when a press is handed to KWin (`org_kde_kwin_fake_input`) and ends when a screen capture of the character cell (KWin `ScreenShot2`, about 0.6 ms each) shows the echo. The echo comes from the terminal driver (`cat >/dev/null`), so no shell or editor is in it.

- It includes: KWin's input handling, the terminal reading the key, the round trip through the pty, drawing, and KWin taking in the new buffer.
- It does not include: the keyboard and USB, KWin's wait for the next repaint, scanout and the screen. On a real monitor each of these adds to every terminal.
- The step between samples is about 1 ms.
- Defaults count: kitty waits a few milliseconds on purpose (`input_delay`, `repaint_delay`) and was not tuned.

**First output** runs from starting the process until text printed by the program inside is on screen. KWin's window animation is off, or its fade would be measured. A blank first frame cannot be told apart from the black desktop, so it is not measured.

**`cat`** ends when `cat` returns, not when the last frame is on screen. **Memory** is the terminal process alone, and includes its share of the GPU driver. **Idle CPU** counts in steps of 0.1 %.

The virtual output repaints at 60 Hz. These are one machine's numbers.

## Where Pulse is slower

**Start: the window comes before the shell.** In a build with timestamps, opening the window and its GPU device took about 0.39 s with an empty shader cache (less once the driver has cached); the font, the socket and starting the shell together took about 20 ms. The shell starts only after the window, because its size is not known before, and because nothing could answer the questions a shell's startup files may ask the terminal while the window is still opening.

**Memory:** in a separate look at the mappings, NVIDIA's libraries were the largest part (about 60 MB of 136 MB in a session where nothing else shared them), then the heap (27 MB).

## Output and idle

Until 31 December Pulse drew a frame after every batch it read and waited for the display each time, which held back the program inside: `cat` of 20 MB took 1.8 s. It now keeps reading between frames and draws once per refresh while output pours in. The timer is set for 60 Hz, so on a faster display a flood is still drawn about 66 times a second.

A flood that never ends, such as `yes`, now takes about three quarters of one core, where it took less than a tenth before, because the program is no longer held back. An idle window wakes only for the graphics driver's own thread; the settings and effect files are watched with inotify, and the cursor timer runs only for a program that asks for a blinking cursor.
