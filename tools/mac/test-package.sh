#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "usage: $0 <package-dir> <artifacts-dir>" >&2
    exit 2
fi

if [ "${GITHUB_ACTIONS:-}" != true ]; then
    echo "this test installs to /Applications and ends running Pulse helpers, so it only runs on a CI machine" >&2
    exit 1
fi

pkg_dir=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
root=$(pwd)
archive="$pkg_dir/pulse-macos-arm64.tar.gz"
checksum="$archive.sha256"

test -s "$archive"
test -s "$checksum"

if [ -e /Applications/Pulse.app ] || [ -L /Applications/Pulse.app ]; then
    echo "test-package.sh: /Applications/Pulse.app already exists before test" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/pulse-pkg-test.XXXXXX")
server_pid=
main_pid=
cleanup() {
    if [ -n "${server_pid:-}" ]; then kill "$server_pid" 2>/dev/null || true; fi
    if [ -n "${main_pid:-}" ]; then kill "$main_pid" 2>/dev/null || true; fi
    pkill -f 'PulseDrop\.app/Contents/MacOS/pulse' 2>/dev/null || true
    pkill -f '/Applications/Pulse\.app/Contents/MacOS/pulse' 2>/dev/null || true
    if [ -e /Applications/Pulse.app ]; then
        /Applications/Pulse.app/Contents/MacOS/pulse --autostart off >/dev/null 2>&1 || true
        rm -rf /Applications/Pulse.app
    fi
    rm -rf "$work"
}
trap cleanup EXIT

log="$out/package-checks.log"
: > "$log"

note() { printf '\n=== %s ===\n' "$*" | tee -a "$log"; }

note "Archive listing and checksum"
(cd "$pkg_dir" && shasum -a 256 -c pulse-macos-arm64.tar.gz.sha256) | tee -a "$log"
tar -tzvf "$archive" > "$out/package-listing.txt"
wc -l "$out/package-listing.txt" | tee -a "$log"
ls -lh "$archive" "$checksum" | tee -a "$log"

note "Extract, codesign, spctl, quarantine, and icon check"
mkdir -p "$work/inspect"
tar -xzf "$archive" -C "$work/inspect"
insp="$work/inspect/Pulse.app"
insp_drop="$insp/Contents/Library/LoginItems/PulseDrop.app"
{
    echo "-- version and icon plists --"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$insp/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$insp/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$insp/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$insp_drop/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$insp_drop/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$insp_drop/Contents/Info.plist"
    echo "-- binary USER string diagnostic --"
    strings "$insp/Contents/MacOS/pulse" | grep -F "/${USER}/" || echo "no /USER/ path in binary"
    echo "-- xattr before quarantine --"
    xattr -lr "$insp" || true
    echo "-- codesign verify --"
    codesign --verify --deep --strict --verbose=2 "$insp" 2>&1
    echo "-- spctl (no quarantine) --"
    spctl --assess --type execute --verbose=4 "$insp" 2>&1 || echo "spctl exit=$?"
    echo "-- spctl (with quarantine) --"
    xattr -w com.apple.quarantine '0081;00000000;Pulse CI;' "$insp"
    xattr -lr "$insp" || true
    spctl --assess --type execute --verbose=4 "$insp" 2>&1 || echo "spctl exit=$?"
} >> "$log" 2>&1

# Render Pulse.icns through AppKit at 16, 32, 128, and 512 points on light and dark backgrounds.
cat > "$work/render-icon.swift" <<'SWIFT'
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count == 3 else {
    fputs("usage: render-icon <icns> <png>\n", stderr)
    exit(2)
}
guard let icon = NSImage(contentsOfFile: args[1]) else {
    fputs("could not load icns\n", stderr)
    exit(1)
}
let sizes: [CGFloat] = [512, 128, 32, 16]
let pad: CGFloat = 24
let rowH: CGFloat = 512 + pad * 2
let width: CGFloat = sizes.reduce(0, +) + pad * CGFloat(sizes.count + 1)
let height: CGFloat = rowH * 2

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(width),
    pixelsHigh: Int(height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let bgs: [NSColor] = [
    NSColor(calibratedRed: 0.90, green: 0.90, blue: 0.91, alpha: 1.0),
    NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.13, alpha: 1.0),
]
for (row, bg) in bgs.enumerated() {
    let rowY = row == 0 ? rowH : 0
    bg.setFill()
    NSRect(x: 0, y: rowY, width: width, height: rowH).fill()
    var x = pad
    for s in sizes {
        let y = rowY + (rowH - s) / 2.0
        icon.draw(in: NSRect(x: x, y: y, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 1.0)
        x += s + pad
    }
}
NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("could not encode png\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: args[2]))
SWIFT
swift "$work/render-icon.swift" "$insp/Contents/Resources/Pulse.icns" "$out/icon-check.png"
test -s "$out/icon-check.png"

# Verify iconutil can unpack Pulse.icns as a valid macOS iconset.
iconutil -c iconset "$insp/Contents/Resources/Pulse.icns" -o "$work/Pulse.iconset"
ls -la "$work/Pulse.iconset" >> "$log"

note "Local HTTP server standing in for GitHub Releases"
srv="$work/server"
mkdir -p "$srv/good" "$srv/bad"
cp "$archive" "$srv/good/pulse-macos-arm64.tar.gz"
cp "$checksum" "$srv/good/pulse-macos-arm64.tar.gz.sha256"
cp "$archive" "$srv/bad/pulse-macos-arm64.tar.gz"
echo "0000000000000000000000000000000000000000000000000000000000000000  pulse-macos-arm64.tar.gz" > "$srv/bad/pulse-macos-arm64.tar.gz.sha256"
cp "$root/install.sh" "$srv/install.sh"

port=$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)
# Include a draft release first (must be skipped) and a prerelease next (must be picked).
cat > "$srv/releases-good.json" <<JSON
[
  {
    "tag_name": "v9.9.9-draft",
    "draft": true,
    "prerelease": true,
    "assets": [
      {"name": "pulse-macos-arm64.tar.gz", "browser_download_url": "http://127.0.0.1:$port/bad/pulse-macos-arm64.tar.gz"},
      {"name": "pulse-macos-arm64.tar.gz.sha256", "browser_download_url": "http://127.0.0.1:$port/bad/pulse-macos-arm64.tar.gz.sha256"}
    ]
  },
  {
    "tag_name": "v0.0.1-beta.1",
    "draft": false,
    "prerelease": true,
    "assets": [
      {"name": "pulse-macos-arm64.tar.gz", "browser_download_url": "http://127.0.0.1:$port/good/pulse-macos-arm64.tar.gz"},
      {"name": "pulse-macos-arm64.tar.gz.sha256", "browser_download_url": "http://127.0.0.1:$port/good/pulse-macos-arm64.tar.gz.sha256"}
    ]
  }
]
JSON
cat > "$srv/releases-bad.json" <<JSON
[
  {
    "tag_name": "v0.0.1-bad",
    "draft": false,
    "prerelease": true,
    "assets": [
      {"name": "pulse-macos-arm64.tar.gz", "browser_download_url": "http://127.0.0.1:$port/bad/pulse-macos-arm64.tar.gz"},
      {"name": "pulse-macos-arm64.tar.gz.sha256", "browser_download_url": "http://127.0.0.1:$port/bad/pulse-macos-arm64.tar.gz.sha256"}
    ]
  }
]
JSON

python3 -m http.server "$port" --bind 127.0.0.1 --directory "$srv" > "$work/http.log" 2>&1 &
server_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
    curl -fsS "http://127.0.0.1:$port/releases-good.json" >/dev/null 2>&1 && break
    sleep 0.2
done

note "Intel Mac and macOS < 15 refusal (before any download)"
fake_bin="$work/fake-bin"
mkdir -p "$fake_bin"
cat > "$fake_bin/uname" <<'SH'
#!/bin/sh
if [ "${1:-}" = "-m" ]; then echo x86_64; else exec /usr/bin/uname "$@"; fi
SH
chmod +x "$fake_bin/uname"
req_before=$(wc -l < "$work/http.log" | tr -d ' ')
if env HOME="$work/intel-home" PATH="$fake_bin:/usr/bin:/bin" \
    PULSE_RELEASE_API="http://127.0.0.1:$port/releases-good.json" \
    /bin/bash "$root/install.sh" > "$work/intel.out" 2> "$work/intel.err"; then
    echo "expected Intel rejection" >&2; exit 1
fi
grep -Fi "Apple Silicon" "$work/intel.err" | tee -a "$log"
rm -f "$fake_bin/uname"

cat > "$fake_bin/sw_vers" <<'SH'
#!/bin/sh
echo "14.7.1"
SH
chmod +x "$fake_bin/sw_vers"
if env HOME="$work/old-home" PATH="$fake_bin:/usr/bin:/bin" \
    PULSE_RELEASE_API="http://127.0.0.1:$port/releases-good.json" \
    /bin/bash "$root/install.sh" > "$work/old.out" 2> "$work/old.err"; then
    echo "expected macOS 14 rejection" >&2; exit 1
fi
grep -Fi "macOS 15" "$work/old.err" | tee -a "$log"
req_after=$(wc -l < "$work/http.log" | tr -d ' ')
test "$req_before" = "$req_after"
echo "zero HTTP requests on rejected systems: OK" | tee -a "$log"

note "Truncated script runs nothing"
trunc_home="$work/trunc-home"
mkdir -p "$trunc_home"
python3 - "$root/install.sh" <<'PY' | env HOME="$trunc_home" /bin/bash
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
sys.stdout.write(text.rsplit("\nmain ", 1)[0] + "\n")
PY
test ! -e "$trunc_home/Applications" && test ! -e "$trunc_home/.local"
python3 - "$root/install.sh" <<'PY' > "$work/mid-trunc.sh"
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
sys.stdout.write(text[:len(text)//2])
PY
if env HOME="$trunc_home" /bin/bash < "$work/mid-trunc.sh" > "$work/mid.out" 2> "$work/mid.err"; then
    echo "expected syntax error on mid-truncated script" >&2; exit 1
fi
test ! -e "$trunc_home/Applications" && test ! -e "$trunc_home/.local"
echo "truncated scripts ran nothing: OK" | tee -a "$log"

note "Wrong sha256 fails without installing"
bad_home="$work/bad-home"
bad_apps="$work/bad-apps"
mkdir -p "$bad_home" "$bad_apps"
if curl -fsSL "http://127.0.0.1:$port/install.sh" | env HOME="$bad_home" \
    PULSE_RELEASE_API="http://127.0.0.1:$port/releases-bad.json" \
    PULSE_APPS_DIR="$bad_apps" \
    /bin/bash > "$work/bad.out" 2> "$work/bad.err"; then
    echo "expected sha256 mismatch failure" >&2; exit 1
fi
grep -Fi "sha256 mismatch" "$work/bad.err" | tee -a "$log"
test ! -e "$bad_apps/Pulse.app"
test ! -e "$bad_home/Applications/Pulse.app"

note "No write access to primary Applications dir falls back to ~/Applications"
ro_apps="$work/ro-apps"
ro_home="$work/ro-home"
mkdir -p "$ro_apps" "$ro_home"
chmod 555 "$ro_apps"
env HOME="$ro_home" PATH="/usr/bin:/bin" PULSE_APPS_DIR="$ro_apps" \
    /bin/bash "$root/install.sh" --archive "$archive" > "$work/ro.out" 2> "$work/ro.err"
chmod 755 "$ro_apps"
cat "$work/ro.out" >> "$log"
test -d "$ro_home/Applications/Pulse.app"
test -x "$ro_home/.local/bin/pulse"
grep -F "$ro_home/Applications/Pulse.app/Contents/MacOS/pulse" "$ro_home/.local/bin/pulse" >/dev/null
grep -F 'export PATH="$HOME/.local/bin:$PATH"' "$work/ro.out" >/dev/null
env HOME="$ro_home" PULSE_APPS_DIR="$ro_apps" /bin/bash "$root/install.sh" --uninstall >> "$log"
test ! -e "$ro_home/Applications/Pulse.app"

note "Refuse foreign app at target"
foreign_apps="$work/foreign-apps"
foreign_home="$work/foreign-home"
mkdir -p "$foreign_apps/Pulse.app/Contents" "$foreign_home"
cat > "$foreign_apps/Pulse.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.other</string>
</dict></plist>
PLIST
if env HOME="$foreign_home" PULSE_APPS_DIR="$foreign_apps" \
    /bin/bash "$root/install.sh" --archive "$archive" > "$work/foreign.out" 2> "$work/foreign.err"; then
    echo "expected foreign app refusal" >&2; exit 1
fi
grep -F "com.example.other" "$work/foreign.err" | tee -a "$log"
test -f "$foreign_apps/Pulse.app/Contents/Info.plist"

note "Install via --archive into clean HOME + writable apps dir"
arch_apps="$work/arch-apps"
arch_home="$work/arch-home"
mkdir -p "$arch_apps" "$arch_home"
env HOME="$arch_home" PULSE_APPS_DIR="$arch_apps" \
    /bin/bash "$root/install.sh" --archive "$archive" >> "$log"
test -d "$arch_apps/Pulse.app"
test -x "$arch_home/.local/bin/pulse"
grep -F "$arch_apps/Pulse.app/Contents/MacOS/pulse" "$arch_home/.local/bin/pulse" >/dev/null

note "Piped install into /Applications and clean HOME via local HTTP server"
clean_home="$work/clean-home"
mkdir -p "$clean_home/.config/pulse-terminal"
printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = 80\nheight = 40\nhotkey = "ctrl+`"\n' \
    > "$clean_home/.config/pulse-terminal/pulse.toml"

curl -fsSL "http://127.0.0.1:$port/install.sh" | env HOME="$clean_home" PATH="/usr/bin:/bin" \
    PULSE_RELEASE_API="http://127.0.0.1:$port/releases-good.json" \
    /bin/bash > "$work/pipe.out" 2> "$work/pipe.err"
cat "$work/pipe.out" | tee -a "$log"
test -d /Applications/Pulse.app
test -x "$clean_home/.local/bin/pulse"
grep -F "/Applications/Pulse.app/Contents/MacOS/pulse" "$clean_home/.local/bin/pulse" >/dev/null
grep -F 'export PATH="$HOME/.local/bin:$PATH"' "$work/pipe.out" >/dev/null
xattr -lr /Applications/Pulse.app >> "$log" 2>&1 || true
codesign --verify --deep --strict /Applications/Pulse.app 2>&1 | tee -a "$log"
spctl --assess --type execute --verbose=4 /Applications/Pulse.app >> "$log" 2>&1 || echo "spctl exit=$?" >> "$log"

note "Launch installed /Applications/Pulse.app, verify helper, toggle, and --autostart"
"$clean_home/.local/bin/pulse" --autostart status | tee "$out/autostart-clean-before.log" | tee -a "$log"
grep -Fx 'off' "$out/autostart-clean-before.log"

env HOME="$clean_home" SHELL=/bin/zsh /Applications/Pulse.app/Contents/MacOS/pulse >"$work/app.out" 2>"$work/app.err" &
main_pid=$!
helper_pid=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.5
    helper_pid=$(pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' | head -n 1 || true)
    if [ -n "$helper_pid" ] && [ -S "${TMPDIR:-/tmp}"/pulse-"$(id -u)"/drop-down-mac.ctl ]; then
        break
    fi
done
echo "main_pid=$main_pid helper_pid=${helper_pid:-MISSING}" | tee -a "$log"
test -n "$helper_pid"
env HOME="$clean_home" "$clean_home/.local/bin/pulse" toggle
sleep 0.3
env HOME="$clean_home" "$clean_home/.local/bin/pulse" toggle

# Test --autostart on/off from /Applications/Pulse.app using the runner's real HOME.
{
    echo "== status before =="
    /Applications/Pulse.app/Contents/MacOS/pulse --autostart status 2>&1; echo "exit=$?"
    echo "== on =="
    /Applications/Pulse.app/Contents/MacOS/pulse --autostart on 2>&1; echo "exit=$?"
    echo "== status after on =="
    /Applications/Pulse.app/Contents/MacOS/pulse --autostart status 2>&1; echo "exit=$?"
    echo "== off =="
    /Applications/Pulse.app/Contents/MacOS/pulse --autostart off 2>&1; echo "exit=$?"
    echo "== status after off =="
    /Applications/Pulse.app/Contents/MacOS/pulse --autostart status 2>&1; echo "exit=$?"
} > "$out/autostart-applications.log"
cat "$out/autostart-applications.log" >> "$log"

note "Upgrade over running copy: main window and drop-down stay alive, settings kept"
cp "$clean_home/.config/pulse-terminal/pulse.toml" "$work/settings.before"
curl -fsSL "http://127.0.0.1:$port/install.sh" | env HOME="$clean_home" PATH="/usr/bin:/bin" \
    PULSE_RELEASE_API="http://127.0.0.1:$port/releases-good.json" \
    /bin/bash > "$work/upgrade.out" 2> "$work/upgrade.err"
cat "$work/upgrade.out" | tee -a "$log"
kill -0 "$main_pid"
echo "main window still running after upgrade: OK (pid=$main_pid)" | tee -a "$log"
kill -0 "$helper_pid"
echo "drop-down still running after upgrade: OK (pid=$helper_pid)" | tee -a "$log"
cmp -s "$work/settings.before" "$clean_home/.config/pulse-terminal/pulse.toml"
echo "settings preserved across upgrade: OK" | tee -a "$log"

# The running drop-down still answers, and a new one starts once it is gone.
env HOME="$clean_home" "$clean_home/.local/bin/pulse" toggle
sleep 0.5
test "$(pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' | head -n 1)" = "$helper_pid"
kill "$helper_pid"
for _ in 1 2 3 4 5 6 7 8 9 10; do
    kill -0 "$helper_pid" 2>/dev/null || break
    sleep 0.3
done
env HOME="$clean_home" "$clean_home/.local/bin/pulse" toggle
sleep 0.5
new_helper_pid=$(pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' | head -n 1 || true)
test -n "$new_helper_pid" && test "$new_helper_pid" != "$helper_pid"
echo "new helper started after toggle: OK (pid=$new_helper_pid)" | tee -a "$log"

kill "$main_pid" 2>/dev/null || true
wait "$main_pid" 2>/dev/null || true
main_pid=

note "Uninstall twice and list remaining files"
env HOME="$clean_home" /bin/bash "$root/install.sh" --uninstall | tee -a "$log"
test ! -e /Applications/Pulse.app
test ! -e "$clean_home/.local/bin/pulse"
if pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' >/dev/null; then
    echo "the drop-down is still running after uninstall" >&2
    exit 1
fi
test -f "$clean_home/.config/pulse-terminal/pulse.toml"
{
    echo "-- remaining under clean_home --"
    find "$clean_home" -maxdepth 4 -print | sort
    echo "-- remaining Pulse entries in /Applications --"
    found_in_apps=$(find /Applications -maxdepth 1 -iname '*pulse*' -print)
    printf '%s\n' "${found_in_apps:-none}"
    echo "-- second uninstall --"
} >> "$log"
env HOME="$clean_home" /bin/bash "$root/install.sh" --uninstall > "$work/un2.out"
cat "$work/un2.out" | tee -a "$log"
grep -Fx 'Pulse is not installed.' "$work/un2.out" >/dev/null
echo "ALL PACKAGE CHECKS PASSED" | tee -a "$log"
