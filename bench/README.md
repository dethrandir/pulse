# Terminal baseline

Numbers to beat, measured before writing the terminal. Median of 4 warm runs on 2026-12-31.

| Terminal | Shell ready | `cat` 20 MB | Memory (PSS) |
|---|---:|---:|---:|
| foot | 19 ms | 149 ms | 6.5 MB |
| Konsole | 158 ms | 404 ms | 23 MB |
| kitty 0.43.1 | 169 ms | 205 ms | 51 MB |
| bterm (Blood 0.0.28) | 251 ms | 136 ms | 76 MB |

Fedora 43, Ryzen 9 7900, RTX 5070 Ti and a Raphael iGPU. Default settings for every terminal.

Read these with care:

- The terminals ran in a hidden `kwin_wayland --virtual` session. A real desktop session can differ, and we did not check which GPU each one used.
- "Shell ready" is when the shell runs its first command. It is not the first painted frame.
- `cat` measures how fast the terminal takes in output, not how fast it draws it.
- Memory counts only the main process and leaves out GPU memory.
- Key-to-screen latency is not measured yet.

Run it with `python3 bench/measure.py`. Set `BTERM` to your `bterm` binary.
