"""Check app and native host externs in cross-compiled Blood IR."""
import re
import sys
from pathlib import Path


def symbols(shards, kind):
    pattern = re.compile(r'^' + kind + r' [^@\n]*@"?([\w.$]+)"?\(', re.M)
    return {name for shard in shards for name in pattern.findall(shard)}


ir_dir, fork = map(Path, sys.argv[1:])
shards = [p.read_text() for p in ir_dir.rglob("*.ll")]
if not shards:
    sys.exit("No LLVM IR shards found")

root = Path(__file__).resolve().parents[2]
host_paths = [root / "tools/mac/phase0.c"]
for path in ("pkg/ui/mac", "pkg/ui/linux/wayland_stubs.c", "pkg/ui/desktop/mac", "pkg/pty", "pkg/ui/terminal/kitty_transfer.c"):
    entry = fork / path
    host_paths.extend(entry.rglob("*") if entry.is_dir() else [entry])
sources = "\n".join(p.read_text() for p in host_paths if p.suffix in (".c", ".m"))
native = re.compile(r"blood_|inotify|epoll|eventfd|timerfd|prctl|getrandom|signalfd|wl_|memfd|pipe2|accept4")
missing = [
    name for name in sorted(symbols(shards, "declare") - symbols(shards, "define"))
    if native.match(name) and not re.search(r"\b" + re.escape(name) + r"\s*\([^;{}]*\)\s*\{", sources)
]
if missing:
    sys.exit("Missing macOS host definitions: " + ", ".join(missing))
print("macOS host externs accounted for")
