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

**The machine was not idle:** other compilers ran at times. The load average was 6 to 9 during the runs below, on 24 threads.

| | Pulse | kitty | foot | Konsole | bterm |
|---|---|---|---|---|---|
| key to screen, median (ms) | **2.0** | 4.5 | 2.2 | 11.6 | 10.2 |
| key to screen, p95 (ms) | **2.9** | 8.3 | 3.0 | 12.4 | 14.8 |
| launch to first output on screen (ms) | 296 | 183 | **32** | 141 | 302 |
| launch to shell running (ms) | 214 | 169 | **15** | 137 | 223 |
| `cat` of 20 MB (ms) | 1777 | 178 | 171 | 420 | **130** |
| memory, PSS (MB) | 71 | 53 | **6** | 23 | 74 |
| idle CPU (% of one core) | 0.2 | 0.0 | 0.0 | 0.0 | 0.2 |

Key latency has 48 samples per terminal over 8 launches, first output 8 launches, the startup rows 7 launches after one cold one, idle two windows of 10 s. Terminals take turns in a random order. Earlier runs at loads up to 30 kept the same order for key latency, with medians within 2 ms of these (Pulse 1.8 to 2.2 ms).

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

**`cat` of much output: it waits for the screen.** Pulse draws a frame after each batch it reads, and presenting waits for the next repaint. In an instrumented build, about 1.2 s of a 1.5 s `cat` was spent presenting (78 frames), 0.1 s reading and parsing, and Pulse used 0.2 s of CPU. A trial build that presented at most every 50 ms while output flowed took 0.19 to 0.24 s. The trial is not in the code.

**Start: the window comes before the shell.** In a build with timestamps, opening the window and its GPU device took 0.2 to 0.6 s; loading the font and preparing the shell together took under 15 ms. The shell starts only after that.

**Memory:** in a separate look at the mappings, NVIDIA's libraries were the largest part (about 60 MB of 136 MB in a session where nothing else shared them), then the heap (27 MB).
