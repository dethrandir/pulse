#!/usr/bin/python3
"""Compare terminals inside a hidden KWin session, so no window steals focus.

Parts (each takes about a minute or two):
  startup  spawn_ms  launch until the shell inside the terminal runs its first command
           cat_ms    time for `cat` of a 20 MB text file inside the terminal
           pss_mb    memory of the terminal process 2 s after start, shared pages split
  latency  key_ms    injected key press until the compositor shows the echoed character
           paint_ms  launch until the shell's first output is on screen
  idle     cpu_pct   CPU time of the terminal and its children while nothing happens,
                     in percent of one core

Every window is resized to 960x600, cursor blinking is off, terminals take turns in a
random order. See bench/README.md for what the numbers do and do not include.

Usage: bench/measure.py [--part startup,latency,idle] [--only pulse,kitty]
                        [--runs 7] [--samples 40] [--pulse PATH]
"""
import argparse, json, os, random, shutil, signal, statistics, subprocess, sys, tempfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
WIDTH, HEIGHT = 1600, 900
KEY_X, KEY_BACKSPACE = 45, 14
GREEN = "\\033[48;2;0;255;0m                    \\033[0m"


def commands(opts, tmp, script):
    """The command line of each terminal and what it adds to the environment."""
    cfg = tmp / "bterm.toml"
    cfg.write_text("")
    return {
        "pulse": ([opts.pulse], {"SHELL": str(script)}),
        "kitty": (["kitty", "--config", "NONE", "-o", "confirm_os_window_close=0",
                   "-o", "cursor_blink_interval=0", str(script)], {}),
        "foot": (["foot", "--config=/dev/null", str(script)], {}),
        "konsole": (["konsole", "--separate", "--nofork", "-e", str(script)], {}),
        "bterm": ([opts.bterm, "--config", str(cfg), "--cmd", f"sh {script}"], {}),
    }


def write_script(path, body):
    path.write_text(f"#!/bin/sh\n{body}\n")
    path.chmod(0o755)
    return path


class Screen:
    """Reads parts of the hidden screen through KWin's ScreenShot2 interface."""

    def __init__(self):
        from gi.repository import Gio, GLib
        self.Gio, self.GLib = Gio, GLib
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)

    def grab(self, x=0, y=0, w=WIDTH, h=HEIGHT):
        read, write = os.pipe()
        fds = self.Gio.UnixFDList.new()
        handle = fds.append(write)
        os.close(write)
        self.bus.call_with_unix_fd_list_sync(
            "org.kde.KWin.ScreenShot2", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2",
            "CaptureArea", self.GLib.Variant("(iiuua{sv}h)", (x, y, w, h, {}, handle)),
            None, 0, 3000, fds)
        del fds
        data = bytearray()
        while chunk := os.read(read, 1 << 20):
            data += chunk
        os.close(read)
        # KWin leaves a few pixels off the end of a large capture, always the same number.
        return bytes(data).ljust(w * h * 4, b"\0")


class Keys:
    def __init__(self, binary):
        self.p = subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def send(self, code, down):
        self.p.stdin.write(f"{code} {int(down)}\n")
        self.p.stdin.flush()
        return int(self.p.stdout.readline())

    def tap(self, code):
        self.send(code, True)
        self.send(code, False)


def changed_box(a, b):
    """The rectangle in which two full screen captures differ."""
    stride = WIDTH * 4
    rows = [y for y in range(HEIGHT) if a[y * stride:(y + 1) * stride] != b[y * stride:(y + 1) * stride]]
    if not rows:
        return None
    left, right = WIDTH, 0
    for y in rows:
        ra, rb = a[y * stride:(y + 1) * stride], b[y * stride:(y + 1) * stride]
        xs = [x for x in range(WIDTH) if ra[x * 4:x * 4 + 4] != rb[x * 4:x * 4 + 4]]
        left, right = min(left, xs[0]), max(right, xs[-1])
    return left, rows[0], right - left + 1, rows[-1] - rows[0] + 1


def green_at(pixels):
    """Offset of the first pure green pixel (the captures are BGRA), or None."""
    at = pixels.find(b"\x00\xff\x00\xff")
    while at >= 0 and at % 4:
        at = pixels.find(b"\x00\xff\x00\xff", at + 1)
    return at // 4 if at >= 0 else None


def wait_until(test, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = test()
        if value is not None and value is not False:
            return value
    return None


class Terminal:
    """One running terminal, killed with everything it started."""

    def __init__(self, name, opts, tmp, script):
        cmd, extra = commands(opts, tmp, script)[name]
        self.start_ns = time.monotonic_ns()
        self.wall_ns = time.time_ns()
        self.p = subprocess.Popen(cmd, env={**os.environ, **extra}, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL, start_new_session=True)

    def resize(self):
        def window():
            found = subprocess.run(["kdotool", "search", "--pid", str(self.p.pid)],
                                   capture_output=True, text=True).stdout.split()
            return found[0] if found else None
        win = wait_until(window, 5)
        if win:
            subprocess.run(["kdotool", "windowsize", win, "960", "600"], capture_output=True)
            subprocess.run(["kdotool", "windowactivate", win], capture_output=True)

    def family(self):
        children = {}
        for stat in Path("/proc").glob("[0-9]*/stat"):
            try:
                fields = stat.read_text().rsplit(")", 1)[1].split()
            except OSError:
                continue
            children.setdefault(int(fields[1]), []).append(int(stat.parent.name))
        todo, found = [self.p.pid], []
        while todo:
            pid = todo.pop()
            found.append(pid)
            todo += children.get(pid, [])
        return found

    def cpu_ticks(self):
        total = 0
        for pid in self.family():
            try:
                fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
            except OSError:
                continue
            total += int(fields[11]) + int(fields[12])
        return total

    def __enter__(self):
        return self

    def __exit__(self, *_):
        family = self.family()
        for pid in reversed(family):
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        self.p.wait()
        time.sleep(0.3)


def pss_mb(pid):
    for line in Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines():
        if line.startswith("Pss:"):
            return int(line.split()[1]) / 1024
    return None


def startup_once(name, opts, tmp, data):
    out = tmp / "out"
    out.unlink(missing_ok=True)
    script = write_script(tmp / "job.sh",
                          f"a=$(date +%s%N); sleep 2; b=$(date +%s%N); cat {data}; c=$(date +%s%N)\n"
                          f"echo $a $b $c > {out}.part; mv {out}.part {out}; sleep 20")
    with Terminal(name, opts, tmp, script) as t:
        time.sleep(0.8)
        t.resize()
        time.sleep(max(0, 1.9 - (time.monotonic_ns() - t.start_ns) / 1e9))
        mem = pss_mb(t.p.pid) if t.p.poll() is None else None
        if not wait_until(lambda: out.exists() or t.p.poll() is not None or time.sleep(0.01), 20) or not out.exists():
            return None
        a, b, c = map(int, out.read_text().split())
        return {"spawn_ms": (a - t.wall_ns) / 1e6, "cat_ms": (c - b) / 1e6, "pss_mb": mem}


def echo_script(tmp):
    """Shows a green mark, then echoes what is typed through the terminal driver alone."""
    return write_script(tmp / "echo.sh", f"printf '\\033[2J\\033[H{GREEN}\\n'; exec cat >/dev/null")


def find_mark(name, opts, tmp, screen):
    """Two launches, thrown away, to learn where the green mark appears."""
    # Konsole remembers its size, so the size is set once before looking.
    with Terminal(name, opts, tmp, echo_script(tmp)) as t:
        time.sleep(1)
        t.resize()
        time.sleep(1)
    with Terminal(name, opts, tmp, echo_script(tmp)) as t:
        def mark():
            time.sleep(0.05)
            return green_at(screen.grab())
        at = wait_until(mark, 10)
        if at is None:
            return None
        return at % WIDTH + 4, at // WIDTH + 4, 4, 4


def latency_once(name, opts, tmp, screen, keys, mark, samples):
    """One launch: the time to the first output, then `samples` key presses."""
    with Terminal(name, opts, tmp, echo_script(tmp)) as t:
        def painted():
            return time.monotonic_ns() if green_at(screen.grab(*mark)) is not None else None
        seen = wait_until(painted, 10)
        paint = None if seen is None else (seen - t.start_ns) / 1e6
        t.resize()
        time.sleep(1.5)

        # Size hints and other passing decorations have to be gone first.
        def still():
            first = screen.grab()
            time.sleep(0.7)
            return screen.grab() == first
        if not wait_until(still, 8):
            raise RuntimeError(f"{name}: the screen does not come to rest")
        before = screen.grab()
        keys.tap(KEY_X)
        time.sleep(0.4)
        typed = screen.grab()
        keys.tap(KEY_BACKSPACE)
        time.sleep(0.4)
        box = changed_box(before, typed)
        if box is None or box[2] > 80 or box[3] > 60:
            raise RuntimeError(f"{name}: typing changed {box}, expected one character cell")
        idle = screen.grab(*box)
        end = time.monotonic() + 0.7
        while time.monotonic() < end:
            if screen.grab(*box) != idle:
                raise RuntimeError(f"{name}: the cell changes on its own")

        times, lost, other = [], 0, 0
        for _ in range(samples):
            time.sleep(random.uniform(0.12, 0.3))
            start = keys.send(KEY_X, True)
            def echoed():
                now = screen.grab(*box)
                return (time.monotonic_ns(), now) if now != idle else None
            seen = wait_until(echoed, 1)
            keys.send(KEY_X, False)
            if seen is None:
                lost += 1
            else:
                times.append((seen[0] - start) / 1e6)
                # The first changed picture should already be the final one.
                time.sleep(0.08)
                other += screen.grab(*box) != seen[1]
            keys.tap(KEY_BACKSPACE)
            if not wait_until(lambda: screen.grab(*box) == idle, 1):
                raise RuntimeError(f"{name}: backspace did not restore the cell")
        return paint, times, lost, other


def idle_once(name, opts, tmp, seconds):
    with Terminal(name, opts, tmp, echo_script(tmp)) as t:
        time.sleep(1)
        t.resize()
        time.sleep(3)
        first, start = t.cpu_ticks(), time.monotonic()
        time.sleep(seconds)
        used = t.cpu_ticks() - first
        return 100 * used / os.sysconf("SC_CLK_TCK") / (time.monotonic() - start)


def p95(values):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(0.95 * len(ordered)))]


def load():
    return " ".join(Path("/proc/loadavg").read_text().split()[:3])


def shuffled(names):
    return random.sample(names, len(names))


def report(part, results):
    for name, row in results.items():
        print(part, name, json.dumps(row), flush=True)


def inside(opts):
    """Runs on the private bus: compositor first, then the chosen parts."""
    tmp = Path(os.environ["HOME"]).parent
    names = [n for n in opts.only.split(",") if shutil.which(commands(opts, tmp, tmp / "x")[n][0][0])]
    print("terminals:", " ".join(names), "| skipped:", " ".join(set(opts.only.split(",")) - set(names)) or "none")
    log = open(tmp / "kwin.log", "w")
    kwin = subprocess.Popen(["kwin_wayland", "--virtual", "--no-lockscreen", "--socket", "wl",
                             "--width", str(WIDTH), "--height", str(HEIGHT)], stdout=log, stderr=log)
    try:
        if not wait_until(lambda: (tmp / "wl").exists() or time.sleep(0.05), 10):
            sys.exit("kwin_wayland did not start")
        time.sleep(1)
        os.environ.update(WAYLAND_DISPLAY="wl", XDG_SESSION_TYPE="wayland", QT_QPA_PLATFORM="wayland")
        screen, keys = Screen(), Keys(str(tmp / "inject"))
        for part in opts.part.split(","):
            print(f"{part}: load before {load()}", flush=True)
            if part == "startup":
                data = tmp / "data.txt"
                line = "2026-12-31 INFO worker=7 path=/srv/app/main.blood:42 took 13ms ok çğıöşü\n"
                data.write_text(line * (20_000_000 // len(line.encode())))
                runs = {n: [] for n in names}
                for i in range(opts.runs + 1):
                    for n in shuffled(names):
                        r = startup_once(n, opts, tmp, data)
                        if r and i:  # the first round is cold
                            runs[n].append(r)
                report(part, {n: {k: round(statistics.median(r[k] for r in v if r[k] is not None), 1)
                                  for k in v[0]} | {"runs": len(v)} if v else "failed" for n, v in runs.items()})
            elif part == "latency":
                marks = {n: find_mark(n, opts, tmp, screen) for n in names}
                got = {n: ([], [], 0, 0) for n in names if marks[n]}
                for _ in range(opts.rounds):
                    for n in shuffled(list(got)):
                        paint, times, lost, other = latency_once(n, opts, tmp, screen, keys, marks[n],
                                                          -(-opts.samples // opts.rounds))
                        paints, all_times, all_lost, all_other = got[n]
                        got[n] = (paints + [paint] if paint else paints, all_times + times,
                                  all_lost + lost, all_other + other)
                report(part, {n: {"key_median_ms": round(statistics.median(t), 1), "key_p95_ms": round(p95(t), 1),
                                  "key_min_ms": round(min(t), 1), "samples": len(t), "lost": lost, "partial": other,
                                  "paint_ms": round(statistics.median(p), 1), "paint_min_ms": round(min(p), 1),
                                  "paint_max_ms": round(max(p), 1), "launches": len(p)}
                              for n, (p, t, lost, other) in got.items()})
            elif part == "idle":
                used = {n: [] for n in names}
                for _ in range(2):
                    for n in shuffled(names):
                        used[n].append(idle_once(n, opts, tmp, opts.idle_seconds))
                report(part, {n: {"cpu_pct": round(statistics.mean(v), 2), "windows": len(v),
                                  "seconds": opts.idle_seconds} for n, v in used.items()})
            print(f"{part}: load after {load()}", flush=True)
    finally:
        kwin.terminate()
        kwin.wait()


def outside(opts, argv):
    """Builds the key injector and starts `inside` with nothing of the real desktop around."""
    with tempfile.TemporaryDirectory(prefix="pulse-bench-", dir=os.environ["XDG_RUNTIME_DIR"]) as name:
        tmp = Path(name)
        xml = HERE.parent / "tools" / "live" / "fake-input.xml"
        subprocess.run(["wayland-scanner", "client-header", xml, tmp / "fake-input.h"], check=True)
        subprocess.run(["wayland-scanner", "private-code", xml, tmp / "protocol.c"], check=True)
        cc = shutil.which("cc", path="/usr/bin") or "cc"
        subprocess.run([cc, "-O2", f"-I{tmp}", HERE / "inject.c", tmp / "protocol.c",
                        "-lwayland-client", "-o", tmp / "inject"], check=True)
        home = tmp / "home"
        (home / ".config").mkdir(parents=True)
        (home / ".config" / "kxkbrc").write_text("[Layout]\nUse=true\nLayoutList=us\n")
        # Without this a new window fades in, and its true colors come late.
        (home / ".config" / "kdeglobals").write_text("[KDE]\nAnimationDurationFactor=0\n")
        # The opening effect would cover the first text.
        (home / ".config" / "pulse-terminal").mkdir()
        (home / ".config" / "pulse-terminal" / "pulse.toml").write_text('[effects]\nopen_window = "none"\n')
        # No service directories: nothing of the desktop can be activated on this bus.
        (tmp / "bus.conf").write_text(
            f"<busconfig><type>session</type><listen>unix:path={tmp}/bus</listen><auth>EXTERNAL</auth>"
            '<policy context="default"><allow send_destination="*" eavesdrop="true"/>'
            '<allow eavesdrop="true"/><allow own="*"/></policy></busconfig>')
        env = {"PATH": "/usr/local/bin:/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": name,
               "LANG": "C.UTF-8", "USER": "user", "LOGNAME": "user", "GTK_A11Y": "none",
               "KWIN_WAYLAND_NO_PERMISSION_CHECKS": "1", "KWIN_SCREENSHOT_NO_PERMISSION_CHECKS": "1"}
        p = subprocess.Popen(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--",
                              "/usr/bin/python3", "-I", __file__, "--inside", *argv], env=env,
                             start_new_session=True)
        try:
            return p.wait()
        finally:
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            time.sleep(0.5)


def main():
    repo_build = HERE.parent / "pulse-new"
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--part", default="startup,latency,idle")
    ap.add_argument("--only", default="pulse,kitty,foot,konsole,bterm")
    ap.add_argument("--runs", type=int, default=7, help="startup: measured launches per terminal")
    ap.add_argument("--samples", type=int, default=40, help="latency: key presses per terminal")
    ap.add_argument("--rounds", type=int, default=4, help="latency: launches per terminal")
    ap.add_argument("--idle-seconds", type=float, default=10)
    ap.add_argument("--pulse", default=str(repo_build) if repo_build.exists() else shutil.which("pulse") or "pulse")
    ap.add_argument("--bterm", default=os.path.expanduser(os.environ.get("BTERM", "~/blood-deneme/bin/bterm")))
    ap.add_argument("--inside", action="store_true", help=argparse.SUPPRESS)
    opts = ap.parse_args()
    opts.pulse = str(Path(opts.pulse).resolve()) if os.sep in opts.pulse else opts.pulse
    if opts.inside:
        inside(opts)
    else:
        argv = sys.argv[1:] + ["--pulse", opts.pulse, "--bterm", opts.bterm]
        sys.exit(outside(opts, argv))


if __name__ == "__main__":
    main()
