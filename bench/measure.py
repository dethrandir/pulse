#!/usr/bin/env python3
"""Compare terminals inside a hidden KWin session, so no window steals focus.

Metrics (median of N runs):
  spawn_ms  launch until the shell inside the terminal runs its first command
            (does not include the first painted frame)
  cat_ms    time for `cat` of a 20 MB text file inside the terminal
  pss_mb    memory of the terminal process 2 s after start, shared pages split

Usage: bench/measure.py [--runs 5] [--only kitty,foot]
"""
import argparse, json, os, shutil, signal, statistics, subprocess, sys, tempfile, time
from pathlib import Path

BTERM = os.path.expanduser(os.environ.get("BTERM", "~/blood-deneme/bin/bterm"))
TERMS = {
    "kitty": ["kitty", "--config", "NONE", "-o", "confirm_os_window_close=0", "sh"],
    "foot": ["foot", "--config=/dev/null", "sh"],
    "konsole": ["konsole", "--separate", "--nofork", "-e", "sh"],
    "bterm": [BTERM, "--config", "{cfg}", "--cmd"],
}


def pss_mb(pid):
    for line in Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines():
        if line.startswith("Pss:"):
            return int(line.split()[1]) / 1024
    return None


def run_once(name, env, tmp, data):
    out = tmp / "out"
    out.unlink(missing_ok=True)
    script = tmp / "job.sh"
    script.write_text(
        f"a=$(date +%s%N); sleep 2; b=$(date +%s%N); cat {data}; c=$(date +%s%N)\n"
        f"echo $a $b $c > {out}.part; mv {out}.part {out}; sleep 20\n"
    )
    cfg = tmp / "bterm.toml"
    cfg.write_text("")
    cmd = [c.format(cfg=cfg) for c in TERMS[name]]
    cmd += [f"sh {script}"] if name == "bterm" else [str(script)]
    start = time.time_ns()
    p = subprocess.Popen(cmd, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    try:
        mem = None
        deadline = time.time() + 15
        while time.time() < deadline and not out.exists():
            if mem is None and time.time_ns() - start > 1_900_000_000:
                mem = pss_mb(p.pid)
            if p.poll() is not None:
                return None
            time.sleep(0.01)
        if not out.exists():
            return None
        a, b, c = map(int, out.read_text().split())
        return {"spawn_ms": (a - start) / 1e6, "cat_ms": (c - b) / 1e6, "pss_mb": mem}
    finally:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        p.wait()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--only", default=",".join(TERMS))
    args = ap.parse_args()
    tmp = Path(tempfile.mkdtemp(prefix="pulse-bench-"))
    data = tmp / "data.txt"
    line = "2026-12-31 INFO worker=7 path=/srv/app/main.blood:42 took 13ms ok çğıöşü\n"
    data.write_text(line * (20_000_000 // len(line.encode())))
    sock = f"pulse-bench-{os.getpid()}"
    kwin = subprocess.Popen(["kwin_wayland", "--virtual", "--no-lockscreen", "--socket", sock, "--width", "1600", "--height", "900"],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        path = Path(os.environ["XDG_RUNTIME_DIR"]) / sock
        for _ in range(100):
            if path.exists():
                break
            time.sleep(0.05)
        else:
            sys.exit("kwin_wayland did not start")
        time.sleep(0.5)
        env = {**os.environ, "WAYLAND_DISPLAY": sock, "XDG_SESSION_TYPE": "wayland", "QT_QPA_PLATFORM": "wayland"}
        env.pop("DISPLAY", None)
        res = {}
        for name in args.only.split(","):
            if not shutil.which(TERMS[name][0]):
                continue
            runs = [r for r in (run_once(name, env, tmp, data) for _ in range(args.runs + 1)) if r][1:]  # drop the cold run
            res[name] = {k: round(statistics.median(r[k] for r in runs if r[k] is not None), 1) for k in runs[0]} | {"runs": len(runs)} if runs else "failed"
            print(name, json.dumps(res[name]), flush=True)
    finally:
        kwin.terminate()
        kwin.wait()
        shutil.rmtree(tmp)


if __name__ == "__main__":
    main()
