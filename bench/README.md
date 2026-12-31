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

Pulse, kitty and foot: two full runs at load averages of 0.3 to 3, both numbers given (first / second). Konsole and bterm: one shorter run at load 0.6.

| | Pulse | kitty | foot | Konsole | bterm |
|---|---|---|---|---|---|
| key to screen, median (ms) | **1.9 / 1.9** | 4.5 / 4.4 | 2.1 / 2.1 | 11.6 | 10.0 |
| key to screen, p95 (ms) | **2.4 / 2.6** | 5.2 / 4.8 | 2.6 / 2.5 | 12.3 | 15.5 |
| launch to first output on screen (ms) | 222 / 222 | 184 / 184 | **36 / 37** | 144 | 285 |
| launch to shell running (ms) | 33 / 33 | 171 / 167 | **16 / 16** | 133 | 202 |
| `cat` of 20 MB (ms) | 156 / 159 | 173 / 181 | 164 / 165 | 424 | **139** |
| memory, PSS (MB) | 62 / 62 | 53 / 53 | **6** | 23 | 74 |
| idle CPU (% of one core) | 0.0 | 0.0 | 0.0 | 0.0 | 0.2 |

The build before 31 December, run in turn with this one, gave 277 / 284 ms to first output, 198 / 202 ms to a running shell and 147 / 160 ms for `cat`.

Key latency has 48 samples per terminal over 8 launches, first output 8 launches, the startup rows 7 launches after one cold one, idle two windows of 10 s. Terminals take turns in a random order.

**Load moves the tail, and sometimes the median.** Earlier runs of the same day, at loads of 6 to 30, gave foot medians from 2.1 to 4.2 ms and p95 up to 9.3 ms; Pulse 1.8 to 2.2 (p95 up to 5.0), kitty 4.4 to 4.5 (p95 up to 8.6). Differences of a millisecond or two between terminals mean little unless the machine is quiet.

## What the numbers mean

**Key to screen** starts when a press is handed to KWin (`org_kde_kwin_fake_input`) and ends when a screen capture of the character cell (KWin `ScreenShot2`, about 0.6 ms each) shows the echo. The echo comes from the terminal driver (`cat >/dev/null`), so no shell or editor is in it.

- It includes: KWin's input handling, the terminal reading the key, the round trip through the pty, drawing, and KWin taking in the new buffer.
- It does not include: the keyboard and USB, KWin's wait for the next repaint, scanout and the screen. On a real monitor each of these adds to every terminal.
- The step between samples is about 1 ms.
- Defaults count: kitty waits a few milliseconds on purpose (`input_delay`, `repaint_delay`) and was not tuned.

**First output** is measured with `open_window = "none"`, as the opening effect would cover the text. It runs from starting the process until text printed by the program inside is on screen. KWin's window animation is off, or its fade would be measured. A blank first frame cannot be told apart from the black desktop, so it is not measured.

**`cat`** ends when `cat` returns, not when the last frame is on screen. **Memory** is the terminal process alone, and includes its share of the GPU driver. **Idle CPU** counts in steps of 0.1 %.

The virtual output repaints at 60 Hz. These are one machine's numbers.

## Where Pulse is slower

**Start: the GPU.** The shell starts as soon as the window has its size and the font is read; the GPU is set up on a thread meanwhile, and what the shell asks the terminal is answered before the first frame. What is left before first text is NVIDIA's Vulkan driver. A warm start on this machine, from a build with timestamps (ms from launch):

| step | done at |
|---|---|
| Wayland connected, window configured | 7 |
| fonts (Fontconfig, FreeType) | 17 |
| shell forked | 27 |
| `sh` or `zsh` with an empty rc running (beside the rest) | 80 |
| Vulkan instance, NVIDIA driver only | 87 |
| Vulkan device | 147 |
| pipelines and buffers | 157 |
| first frame presented | 173 |

kitty, which draws with OpenGL, shows its first text about 40 ms earlier. With an empty shader and font cache, which is the first start after installing or after a driver update, the pipelines took about 180 ms more.

Only the driver of the compositor's GPU is opened: linux-dmabuf names the device, and without it the driver every GPU in the machine shares is taken. If that driver fails, every driver is tried in the same launch. Nothing is chosen when `VK_DRIVER_FILES`, `VK_ICD_FILENAMES`, `VK_ADD_DRIVER_FILES`, `VK_LOADER_DRIVERS_SELECT`, `VK_LOADER_DRIVERS_DISABLE`, `VK_LOADER_DEVICE_SELECT`, `MESA_VK_DEVICE_SELECT`, `DRI_PRIME`, `__NV_PRIME_RENDER_OFFLOAD` or `__VK_LAYER_NV_optimus` is set. The variable Pulse sets for the loader is taken back once the driver is open and never reaches the shell.

On this hybrid machine the AMD driver alone cannot be used: the compositor draws on the NVIDIA card and refuses the other GPU's buffers (`importing the supplied dmabufs failed`), which ends the connection.

**Memory:** in a separate look at the mappings, NVIDIA's libraries were the largest part (about 60 MB of 136 MB in a session where nothing else shared them), then the heap (27 MB).

## Output and idle

Until 31 December Pulse drew a frame after every batch it read and waited for the display each time, which held back the program inside: `cat` of 20 MB took 1.8 s. It now keeps reading between frames while output pours in, and draws when the display can take a frame.

Drawing follows the refresh rate the compositor reports for the display the window is on. Frames a second in a hidden KWin session whose virtual output was given a 199.6 Hz mode, counted with timestamps:

| | 60 Hz | 200 Hz before | 200 Hz now |
|---|---|---|---|
| heartbeat, news strip, `clear` effect, glitch | 60 | 200 | 200 |
| wheel scrolling (median interval) | | 60 | 170 |
| `yes` | 60 | 51 | 110 to 160 |
| `cat` of 20 MB (ms, timed in the shell, medians of three runs) | | 131 to 143 | 150 to 160 |

The effects already kept up at 200 Hz, because the display's turn wakes the window; the news strip moved slower there, as it counted in whole milliseconds. `yes` is limited by reading its many short lines. `max_fps` at 144, 90 and 30 gave 144, 90 and 30 frames a second. At 200 Hz `cat` is 10 to 20 % slower than before, the price of the extra frames; at 60 Hz it is unchanged, as are key latency, start and idle CPU.

A flood that never ends, such as `yes`, now takes about three quarters of one core, where it took less than a tenth before, because the program is no longer held back. An idle window wakes only for the graphics driver's own thread; the settings and effect files are watched with inotify, and the cursor timer runs only for a program that asks for a blinking cursor.
