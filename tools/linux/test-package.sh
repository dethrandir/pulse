#!/usr/bin/env bash
set -euo pipefail

# Tests the Linux one-line install, upgrade, render, and uninstall flow against
# a local HTTP server imitating the GitHub Releases API.
#
# Usage:
#   test-package.sh <package-dir> <artifacts-dir> [--missing-libs-only]
#
# Safe to run inside clean containers or locally: never touches the real HOME
# or desktop. Everything runs under a temporary directory with env -i.

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    echo "usage: $0 <package-dir> <artifacts-dir> [--missing-libs-only]" >&2
    exit 2
fi

missing_only=0
if [ "${3:-}" = "--missing-libs-only" ]; then
    missing_only=1
fi

pkg_dir=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../.." && pwd)

raw_arch=$(uname -m)
case "$raw_arch" in
    x86_64|amd64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) echo "test-package.sh: unsupported arch '$raw_arch'" >&2; exit 2 ;;
esac

tar_name="pulse-linux-$arch.tar.gz"
archive="$pkg_dir/$tar_name"
checksum="$archive.sha256"
test -s "$archive"
test -s "$checksum"

work=$(mktemp -d "${TMPDIR:-/tmp}/pulse-linux-test.XXXXXX")
server_pid=
weston_pid=
pulse_pid=
cleanup() {
    [ -n "${pulse_pid:-}" ] && kill "$pulse_pid" 2>/dev/null || true
    [ -n "${weston_pid:-}" ] && kill "$weston_pid" 2>/dev/null || true
    [ -n "${server_pid:-}" ] && kill "$server_pid" 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT

log="$out/package-checks.log"
: > "$log"
note() { printf '\n=== %s ===\n' "$*" | tee -a "$log"; }

clean_env() {
    local h=$1 extra_path=${2:-}
    mkdir -p "$h"
    env -i \
        HOME="$h" \
        PATH="${extra_path:+$extra_path:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
        DBUS_SESSION_BUS_ADDRESS= \
        LANG=C.UTF-8 \
        TERM=xterm-256color \
        TMPDIR="$work/tmp" \
        "${@:3}"
}
mkdir -p "$work/tmp"

note "Checksum and archive contents ($arch)"
(cd "$pkg_dir" && sha256sum -c "$tar_name.sha256") | tee -a "$log"
tar -tzvf "$archive" > "$out/package-listing.txt"
ls -lh "$archive" "$checksum" | tee -a "$log"

if [ "$missing_only" -eq 1 ]; then
    note "Missing system libraries check (real minimal container)"
    ml_home="$work/ml-home"
    mkdir -p "$ml_home"
    if clean_env "$ml_home" "" /bin/sh "$root/install.sh" --archive "$archive" > "$work/ml.out" 2> "$work/ml.err"; then
        echo "expected missing-library refusal in minimal container" >&2
        cat "$work/ml.out" "$work/ml.err" >&2
        exit 1
    fi
    cat "$work/ml.err" | tee -a "$log"
    grep -qi 'missing system libraries' "$work/ml.err"
    grep -qiE 'apt install|dnf install|pacman -S|zypper install' "$work/ml.err"
    test ! -e "$ml_home/.local"
    test ! -e "$ml_home/.config"
    echo "missing-library refusal verified with zero files installed" | tee -a "$log"
    exit 0
fi

note "Start local HTTP server imitating GitHub Releases API"
srv="$work/server"
mkdir -p "$srv/good" "$srv/bad"
cp "$archive" "$srv/good/$tar_name"
cp "$checksum" "$srv/good/$tar_name.sha256"
cp "$archive" "$srv/bad/$tar_name"
echo "0000000000000000000000000000000000000000000000000000000000000000  $tar_name" > "$srv/bad/$tar_name.sha256"
cp "$root/install.sh" "$srv/install.sh"

port=$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)

# Draft release first (must be skipped), prerelease next (must be picked).
cat > "$srv/releases-good.json" <<JSON
[
  {
    "tag_name": "v9.9.9-draft",
    "draft": true,
    "prerelease": true,
    "author": {"login": "bot", "id": 1},
    "assets": [
      {"name": "$tar_name", "browser_download_url": "http://127.0.0.1:$port/bad/$tar_name"},
      {"name": "$tar_name.sha256", "browser_download_url": "http://127.0.0.1:$port/bad/$tar_name.sha256"}
    ]
  },
  {
    "tag_name": "v0.0.1-beta.1",
    "draft": false,
    "prerelease": true,
    "author": {"login": "maintainer", "id": 2},
    "assets": [
      {"name": "unrelated.txt", "browser_download_url": "http://127.0.0.1:$port/bad/nope"},
      {"name": "$tar_name", "browser_download_url": "http://127.0.0.1:$port/good/$tar_name"},
      {"name": "$tar_name.sha256", "browser_download_url": "http://127.0.0.1:$port/good/$tar_name.sha256"}
    ]
  }
]
JSON

# Also test minified single-line JSON.
python3 - "$srv/releases-good.json" "$srv/releases-minified.json" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    data = json.load(f)
with open(sys.argv[2], "w") as f:
    json.dump(data, f, separators=(",", ":"))
PY

cat > "$srv/releases-bad.json" <<JSON
[
  {
    "tag_name": "v0.0.1-bad",
    "draft": false,
    "prerelease": true,
    "assets": [
      {"name": "$tar_name", "browser_download_url": "http://127.0.0.1:$port/bad/$tar_name"},
      {"name": "$tar_name.sha256", "browser_download_url": "http://127.0.0.1:$port/bad/$tar_name.sha256"}
    ]
  }
]
JSON

python3 -m http.server "$port" --bind 127.0.0.1 --directory "$srv" > "$work/http.log" 2>&1 &
server_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    curl -fsS "http://127.0.0.1:$port/releases-good.json" >/dev/null 2>&1 && break
    sleep 0.2
done
curl -fsS "http://127.0.0.1:$port/releases-good.json" >/dev/null

# Also check POSIX shell syntax cleanly.
note "Shell syntax check (sh and bash)"
/bin/sh -n "$root/install.sh"
/bin/bash -n "$root/install.sh"
echo "sh -n and bash -n: OK" | tee -a "$log"

note "Truncated script runs nothing (| sh and | bash)"
for sh_bin in /bin/sh /bin/bash; do
    th="$work/trunc-$(basename "$sh_bin")"
    mkdir -p "$th"
    python3 - "$root/install.sh" <<'PY' | clean_env "$th" "" "$sh_bin"
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
sys.stdout.write(text.rsplit("\nmain ", 1)[0] + "\n")
PY
    test ! -e "$th/.local"
    test ! -e "$th/.config"
done
echo "truncated script (sh and bash): OK" | tee -a "$log"

note "HTTPS-only rejection"
http_home="$work/http-home"
mkdir -p "$http_home"
if clean_env "$http_home" "" "PULSE_RELEASE_API=http://example.com/releases" /bin/sh < "$srv/install.sh" > "$work/http.out" 2> "$work/http.err"; then
    echo "expected non-HTTPS API rejection" >&2; exit 1
fi
cat "$work/http.err" | tee -a "$log"
grep -qi 'HTTPS' "$work/http.err"

note "Unsupported CPU refusal (zero HTTP requests)"
fake_cpu="$work/fake-cpu"
mkdir -p "$fake_cpu"
cat > "$fake_cpu/uname" <<'SH'
#!/bin/sh
if [ "${1:-}" = "-m" ]; then echo riscv64; else exec /usr/bin/uname "$@"; fi
SH
chmod +x "$fake_cpu/uname"
req_before=$(wc -l < "$work/http.log" | tr -d ' ')
if clean_env "$work/cpu-home" "$fake_cpu" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-good.json" /bin/sh < "$srv/install.sh" > "$work/cpu.out" 2> "$work/cpu.err"; then
    echo "expected unsupported CPU rejection" >&2; exit 1
fi
cat "$work/cpu.err" | tee -a "$log"
grep -qi 'riscv64' "$work/cpu.err"
req_after=$(wc -l < "$work/http.log" | tr -d ' ')
test "$req_before" = "$req_after"
echo "unsupported CPU zero requests: OK" | tee -a "$log"

note "Too-old glibc refusal (zero HTTP requests)"
fake_glibc="$work/fake-glibc"
mkdir -p "$fake_glibc"
cat > "$fake_glibc/getconf" <<'SH'
#!/bin/sh
if [ "${1:-}" = "GNU_LIBC_VERSION" ]; then echo "glibc 2.31"; else exec /usr/bin/getconf "$@"; fi
SH
chmod +x "$fake_glibc/getconf"
req_before=$(wc -l < "$work/http.log" | tr -d ' ')
if clean_env "$work/glibc-home" "$fake_glibc" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-good.json" /bin/sh < "$srv/install.sh" > "$work/glibc.out" 2> "$work/glibc.err"; then
    echo "expected old glibc rejection" >&2; exit 1
fi
cat "$work/glibc.err" | tee -a "$log"
grep -qi 'glibc' "$work/glibc.err"
req_after=$(wc -l < "$work/http.log" | tr -d ' ')
test "$req_before" = "$req_after"
echo "old glibc zero requests: OK" | tee -a "$log"

note "Simulated missing system library refusal"
fake_ldd="$work/fake-ldd"
mkdir -p "$fake_ldd"
cat > "$fake_ldd/ldd" <<'SH'
#!/bin/sh
cat <<'E'
	linux-vdso.so.1 (0x00007ffc)
	libcairo.so.2 => not found
	libxcb-randr.so.0 => not found
	libc.so.6 => /lib/x86_64-linux-gnu/libc.so.6 (0x00007f)
E
SH
chmod +x "$fake_ldd/ldd"
ml_home="$work/ml-sim-home"
if clean_env "$ml_home" "$fake_ldd" /bin/sh "$root/install.sh" --archive "$archive" > "$work/ml.out" 2> "$work/ml.err"; then
    echo "expected missing library refusal" >&2; exit 1
fi
cat "$work/ml.err" | tee -a "$log"
grep -q 'libcairo.so.2' "$work/ml.err"
grep -q 'libxcb-randr.so.0' "$work/ml.err"
grep -qiE 'apt install|dnf install|pacman -S|zypper install' "$work/ml.err"
test ! -e "$ml_home/.local"
echo "missing library refusal: OK" | tee -a "$log"

note "Bad SHA-256 checksum refusal"
bad_home="$work/bad-home"
if curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$bad_home" "" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-bad.json" /bin/sh > "$work/bad.out" 2> "$work/bad.err"; then
    echo "expected bad checksum refusal" >&2; exit 1
fi
cat "$work/bad.err" | tee -a "$log"
grep -qi 'sha256 mismatch' "$work/bad.err"
test ! -e "$bad_home/.local"
test ! -e "$bad_home/.config"
echo "bad checksum refusal: OK" | tee -a "$log"

note "One-line install via | sh (curl, draft skipped, prerelease picked)"
sh_home="$work/sh-home"
curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$sh_home" "" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-good.json" /bin/sh 2>&1 | tee -a "$log"
test -x "$sh_home/.local/bin/pulse"
test -f "$sh_home/.local/lib/pulse-terminal/libwgpu_native.so"
test -f "$sh_home/.local/share/applications/pulse.desktop"
grep -q '^Actions=drop-down;$' "$sh_home/.local/share/applications/pulse.desktop"
grep -q '^\[Desktop Action drop-down\]$' "$sh_home/.local/share/applications/pulse.desktop"
grep -q '^Name\[tr\]=Açılır uçbirim$' "$sh_home/.local/share/applications/pulse.desktop"
test -f "$sh_home/.local/share/applications/pulse-toggle.desktop"
test -f "$sh_home/.local/share/icons/hicolor/scalable/apps/pulse.svg"
test -f "$sh_home/.config/autostart/pulse-drop-down.desktop"
test -f "$sh_home/.local/share/pulse-terminal/licenses/LICENSE"
test -f "$sh_home/.local/share/pulse-terminal/licenses/wgpu-native/LICENSE.MIT"
test -f "$sh_home/.local/share/pulse-terminal/licenses/wgpu-native/LICENSE.APACHE"
test -f "$sh_home/.local/share/pulse-terminal/installed"

# Check dynamic loader resolves bundled libwgpu_native.so via $ORIGIN (no LD_LIBRARY_PATH, no /usr/local/lib).
ldd_check=$(env -u LD_LIBRARY_PATH ldd "$sh_home/.local/bin/pulse")
printf '%s\n' "$ldd_check" | tee -a "$log"
wgpu_resolved=$(printf '%s\n' "$ldd_check" | awk '$1 == "libwgpu_native.so" { print $3 }')
test -n "$wgpu_resolved"
test "$(realpath "$wgpu_resolved")" = "$(realpath "$sh_home/.local/lib/pulse-terminal/libwgpu_native.so")"
! printf '%s\n' "$ldd_check" | grep -q 'not found'
! printf '%s\n' "$ldd_check" | grep -q '/usr/local/lib'

# Run the closest existing non-window CLI command.
clean_env "$sh_home" "" "$sh_home/.local/bin/pulse" --help | tee -a "$log"
echo "pulse --help: OK" | tee -a "$log"

note "One-line install via | bash (minified JSON)"
bash_home="$work/bash-home"
curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$bash_home" "" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-minified.json" /bin/bash 2>&1 | tee -a "$log"
clean_env "$bash_home" "" "$bash_home/.local/bin/pulse" --help >/dev/null
echo "| bash with minified JSON: OK" | tee -a "$log"

note "One-line install using wget only (curl absent from PATH)"
if command -v wget >/dev/null 2>&1; then
    wget_bin="$work/wget-only-bin"
    mkdir -p "$wget_bin"
    # Symlink needed tools without curl.
    for t in sh awk sed grep tr cut cat cp mv rm mkdir rmdir chmod cmp find sort head tail wc id uname getconf ldd ldconfig sha256sum tar gzip mktemp touch basename dirname wget; do
        p=$(command -v "$t" 2>/dev/null || true)
        [ -n "$p" ] && ln -sf "$p" "$wget_bin/$t"
    done
    wget_home="$work/wget-home"
    mkdir -p "$wget_home"
    env -i HOME="$wget_home" PATH="$wget_bin" TMPDIR="$work/tmp" \
        PULSE_RELEASE_API="http://127.0.0.1:$port/releases-good.json" \
        "$wget_bin/sh" < "$srv/install.sh" 2>&1 | tee -a "$log"
    test -x "$wget_home/.local/bin/pulse"
    clean_env "$wget_home" "" "$wget_home/.local/bin/pulse" --help >/dev/null
    echo "wget-only install: OK" | tee -a "$log"
else
    echo "note: wget not installed in this environment, skipping wget-only check" | tee -a "$log"
fi

note "--no-autostart removes prior autostart file"
curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$sh_home" "" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-good.json" /bin/sh -s -- --no-autostart 2>&1 | tee -a "$log"
test ! -e "$sh_home/.config/autostart/pulse-drop-down.desktop"
echo "--no-autostart: OK" | tee -a "$log"

note "Foreign file refusal"
for_home="$work/foreign-home"
mkdir -p "$for_home/.local/bin" "$for_home/.local/lib/pulse-terminal"
echo '#!/bin/sh' > "$for_home/.local/bin/pulse"
chmod 755 "$for_home/.local/bin/pulse"
if clean_env "$for_home" "" /bin/sh "$root/install.sh" --archive "$archive" > "$work/for.out" 2> "$work/for.err"; then
    echo "expected foreign binary refusal" >&2; exit 1
fi
cat "$work/for.err" | tee -a "$log"
grep -qi 'was not installed by this script' "$work/for.err"
test ! -e "$for_home/.local/lib/pulse-terminal/libwgpu_native.so"
test ! -e "$for_home/.local/share/applications/pulse.desktop"

for_lib_home="$work/foreign-lib-home"
mkdir -p "$for_lib_home/.local/lib/pulse-terminal"
echo 'foreign lib' > "$for_lib_home/.local/lib/pulse-terminal/libwgpu_native.so"
if clean_env "$for_lib_home" "" /bin/sh "$root/install.sh" --archive "$archive" > "$work/forlib.out" 2> "$work/forlib.err"; then
    echo "expected foreign lib refusal" >&2; exit 1
fi
cat "$work/forlib.err" | tee -a "$log"
grep -qi 'was not installed by this script' "$work/forlib.err"
test ! -e "$for_lib_home/.local/bin/pulse"
echo "foreign file refusal (bin and lib): OK" | tee -a "$log"

note "Upgrade from clone-style install to package and full uninstall"
clone_home="$work/clone-home"
mkdir -p "$clone_home/.local/bin" "$clone_home/.local/share/applications" "$clone_home/.local/share/icons/hicolor/scalable/apps" "$clone_home/.config/autostart" "$clone_home/.local/share/pulse-terminal"
tar -xzf "$archive" -C "$work" bin/pulse assets/pulse.svg
cp "$work/bin/pulse" "$clone_home/.local/bin/pulse"
chmod 755 "$clone_home/.local/bin/pulse"
cp "$work/assets/pulse.svg" "$clone_home/.local/share/icons/hicolor/scalable/apps/pulse.svg"
printf '[Desktop Entry]\nName=Pulse\n' > "$clone_home/.local/share/applications/pulse.desktop"
printf '[Desktop Entry]\nName=Pulse drop-down\n' > "$clone_home/.local/share/applications/pulse-toggle.desktop"
printf '[Desktop Entry]\nName=Pulse drop-down\n' > "$clone_home/.config/autostart/pulse-drop-down.desktop"
{
    for f in \
        "$clone_home/.local/bin/pulse" \
        "$clone_home/.local/share/applications/pulse.desktop" \
        "$clone_home/.local/share/icons/hicolor/scalable/apps/pulse.svg" \
        "$clone_home/.local/share/applications/pulse-toggle.desktop" \
        "$clone_home/.config/autostart/pulse-drop-down.desktop"; do
        printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"
    done
} > "$clone_home/.local/share/pulse-terminal/installed"
curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$clone_home" "" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-good.json" /bin/sh 2>&1 | tee -a "$log"
test -f "$clone_home/.local/lib/pulse-terminal/libwgpu_native.so"
test -f "$clone_home/.local/share/pulse-terminal/licenses/LICENSE"
clean_env "$clone_home" "" "$clone_home/.local/bin/pulse" --help >/dev/null
curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$clone_home" "" /bin/sh -s -- --uninstall 2>&1 | tee -a "$log"
test ! -e "$clone_home/.local/bin/pulse"
test ! -e "$clone_home/.local/lib/pulse-terminal"
test ! -e "$clone_home/.local/share/pulse-terminal"
test ! -e "$clone_home/.local/share/applications/pulse.desktop"
test ! -e "$clone_home/.local/share/applications/pulse-toggle.desktop"
test ! -e "$clone_home/.local/share/icons/hicolor/scalable/apps/pulse.svg"
test ! -e "$clone_home/.config/autostart/pulse-drop-down.desktop"
echo "clone-to-package upgrade and full uninstall: OK" | tee -a "$log"

note "Headless Wayland render (software GPU) + screenshot + upgrade over running copy"
if command -v weston >/dev/null 2>&1; then
    rt="$work/xdg-rt"
    mkdir -m 700 "$rt"
    wl_sock="wl-pulse-test"
    # Support both weston <= 10 (headless-backend.so / --use-pixman) and weston >= 11 (headless / --renderer=pixman).
    weston_backend="headless"
    weston_renderer="--renderer=pixman"
    if weston --help 2>&1 | grep -q 'headless-backend\.so'; then
        weston_backend="headless-backend.so"
        weston_renderer="--use-pixman"
    fi
    env -i XDG_RUNTIME_DIR="$rt" HOME="$sh_home" WLR_RENDERER=pixman \
        weston --backend="$weston_backend" "$weston_renderer" --width=1024 --height=640 \
        --socket="$wl_sock" --no-config --debug > "$work/weston.log" 2>&1 &
    weston_pid=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        [ -S "$rt/$wl_sock" ] && break
        sleep 0.2
    done
    if [ ! -S "$rt/$wl_sock" ]; then
        cat "$work/weston.log" >&2
        echo "weston did not create socket $rt/$wl_sock" >&2
        exit 1
    fi

    # Offscreen software-GPU screenshot through pulse --shot.
    if env -i HOME="$sh_home" XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY="$wl_sock" \
        PATH="/usr/local/bin:/usr/bin:/bin" SHELL="/bin/sh" LANG=C.UTF-8 \
        WGPU_POWER_PREF=low \
        timeout 30 "$sh_home/.local/bin/pulse" --type 'echo pulse-linux-ci' --shot "$out/pulse-shot.png" > "$work/shot.log" 2>&1; then
        test -s "$out/pulse-shot.png"
        ls -lh "$out/pulse-shot.png" | tee -a "$log"
    else
        cat "$work/shot.log" >&2
        echo "pulse --shot failed" >&2
        exit 1
    fi

    # Start a live Pulse window inside headless weston, screenshot it, then upgrade over it!
    env -i HOME="$sh_home" XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY="$wl_sock" \
        PATH="/usr/local/bin:/usr/bin:/bin" SHELL="/bin/sh" LANG=C.UTF-8 \
        "$sh_home/.local/bin/pulse" --type 'echo running-before-upgrade' > "$work/live.log" 2>&1 &
    pulse_pid=$!
    sleep 3
    if ! kill -0 "$pulse_pid" 2>/dev/null; then
        echo "live Pulse exited early:" >&2
        cat "$work/live.log" "$work/weston.log" >&2
        exit 1
    fi
    if command -v weston-screenshooter >/dev/null 2>&1; then
        (
            cd "$out"
            env -i XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY="$wl_sock" PATH="/usr/bin:/bin" \
                weston-screenshooter > "$work/shooter.log" 2>&1 || true
        )
        ws_png=$(ls -t "$out"/wayland-screenshot-*.png 2>/dev/null | head -n 1 || true)
        if [ -n "$ws_png" ]; then
            mv "$ws_png" "$out/weston-window.png"
            ls -lh "$out/weston-window.png" | tee -a "$log"
        else
            echo "note: weston-screenshooter produced no file" | tee -a "$log"
            cat "$work/shooter.log" >> "$log" || true
        fi
    fi

    old_bin_inode=$(stat -c '%i' "$sh_home/.local/bin/pulse")
    old_lib_inode=$(stat -c '%i' "$sh_home/.local/lib/pulse-terminal/libwgpu_native.so")
    curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$sh_home" "" "PULSE_RELEASE_API=http://127.0.0.1:$port/releases-good.json" /bin/sh 2>&1 | tee -a "$log"
    new_bin_inode=$(stat -c '%i' "$sh_home/.local/bin/pulse")
    new_lib_inode=$(stat -c '%i' "$sh_home/.local/lib/pulse-terminal/libwgpu_native.so")
    test "$old_bin_inode" != "$new_bin_inode"
    test "$old_lib_inode" != "$new_lib_inode"
    kill -0 "$pulse_pid"
    clean_env "$sh_home" "" "$sh_home/.local/bin/pulse" --help >/dev/null
    echo "upgrade over running Pulse: PID $pulse_pid stayed alive, inodes replaced atomically" | tee -a "$log"
    kill "$pulse_pid" 2>/dev/null || true
    wait "$pulse_pid" 2>/dev/null || true
    pulse_pid=
    kill "$weston_pid" 2>/dev/null || true
    wait "$weston_pid" 2>/dev/null || true
    weston_pid=
else
    echo "note: weston not available in this environment, skipping headless window test" | tee -a "$log"
fi

note "Uninstall leaves nothing but settings, second uninstall succeeds cleanly"
mkdir -p "$sh_home/.config/pulse-terminal" "$sh_home/.cache/pulse/shell"
echo 'font_size = 13' > "$sh_home/.config/pulse-terminal/pulse.toml"
echo 'cached' > "$sh_home/.cache/pulse/shell/test"
curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$sh_home" "" /bin/sh -s -- --uninstall 2>&1 | tee -a "$log"
test ! -e "$sh_home/.local/bin/pulse"
test ! -e "$sh_home/.local/lib/pulse-terminal"
test ! -e "$sh_home/.local/share/pulse-terminal"
test ! -e "$sh_home/.local/share/applications/pulse.desktop"
test ! -e "$sh_home/.local/share/applications/pulse-toggle.desktop"
test ! -e "$sh_home/.local/share/icons/hicolor/scalable/apps/pulse.svg"
test ! -e "$sh_home/.config/autostart/pulse-drop-down.desktop"
test ! -e "$sh_home/.cache/pulse"
test -f "$sh_home/.config/pulse-terminal/pulse.toml"
grep -q 'font_size = 13' "$sh_home/.config/pulse-terminal/pulse.toml"

second_out=$(curl -fsSL "http://127.0.0.1:$port/install.sh" | clean_env "$sh_home" "" /bin/sh -s -- --uninstall 2>&1)
printf '%s\n' "$second_out" | tee -a "$log"
printf '%s\n' "$second_out" | grep -q 'Pulse is not installed.'
test -f "$sh_home/.config/pulse-terminal/pulse.toml"
echo "uninstall and second uninstall: OK" | tee -a "$log"

printf '\nALL LINUX PACKAGE CHECKS PASSED\n' | tee -a "$log"
