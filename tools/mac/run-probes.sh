#!/usr/bin/env bash
set -euo pipefail

out=$(cd "$1" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R package.blood package.lock src tools "$work/"
cd "$work"
cp tools/mac/panel.blood src/mac_probe.blood
python3 - <<'PY'
from pathlib import Path
path = Path("package.blood")
manifest = path.read_text().replace('"pulse_mac_private_dir"]', '"pulse_mac_private_dir", "pulse_mac_probe_identity", "pulse_mac_probe_inspect"]')
manifest = manifest.replace('"src/native/host_macos.c"]', '"src/native/host_macos.c", "tools/mac/panel.m"], c_flags: ["-fobjc-arc"]')
path.write_text(manifest)
PY
if [[ ${2:-} == ir ]]; then
    blood build pulse.mac_probe.main --dev --target aarch64-apple-darwin --emit ir -o "$out/probe-ir"
    exit
fi
blood build pulse.mac_probe.main --dev -o "$work/probe"

bundle() {
    local app=$1 name=$2 id=$3 agent=$4
    mkdir -p "$app/Contents/MacOS"
    cp "$work/probe" "$app/Contents/MacOS/probe"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>probe</string>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><$agent/>
</dict></plist>
PLIST
    codesign --force --sign - "$app"
}

app="$work/Pulse.app"
drop="$app/Contents/Library/LoginItems/PulseDrop.app"
bundle "$app" Pulse io.github.dethrandir.pulse false
bundle "$drop" PulseDrop io.github.dethrandir.pulse.drop true
codesign --force --sign - "$app"

# Exercise curl with a runner-local server so no unsigned build is published as a release.
ditto -c -k --keepParent "$app" "$work/Pulse.zip"
python3 -m http.server 8765 --bind 127.0.0.1 >"$work/http.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true; rm -rf "$work"' EXIT
curl --fail --retry 4 --retry-connrefused http://127.0.0.1:8765/Pulse.zip -o "$work/download.zip"
mkdir "$work/download"
ditto -x -k "$work/download.zip" "$work/download"

inspect() {
    echo "== $1 =="
    shift
    xattr -lr "$@"
    codesign --verify --deep --strict --verbose=2 "$@" 2>&1
    spctl --assess --type execute --verbose=4 "$@" 2>&1 || echo "spctl exit=$?"
}

app="$work/download/Pulse.app"
drop="$app/Contents/Library/LoginItems/PulseDrop.app"
{
    echo "Archive attributes after curl"
    xattr -l "$work/download.zip"
    inspect curl "$app"
    open --stdout "$out/window.log" --stderr "$out/window.err" "$app" --args window "$out/window.png"
    open --stdout "$out/panel.log" --stderr "$out/panel.err" "$drop" --args panel "$out/panel.png"
    for _ in {1..15}; do
        [[ -s "$out/window.png" && -s "$out/panel.png" ]] && break
        sleep 1
    done
    xattr -w com.apple.quarantine '0081;00000000;Pulse CI;' "$app"
    inspect quarantine "$app"
} 2>&1 | tee "$out/bundles.log"
