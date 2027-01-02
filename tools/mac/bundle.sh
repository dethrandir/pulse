#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    echo "usage: $0 <pulse-binary> <output-dir> [sign-identity]" >&2
    exit 2
fi

binary=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
identity=${3:--}
root=$(cd "$(dirname "$0")" && pwd)

app="$out/Pulse.app"
drop="$app/Contents/Library/LoginItems/PulseDrop.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$drop/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/pulse"
cp "$binary" "$drop/Contents/MacOS/pulse"
chmod +x "$app/Contents/MacOS/pulse" "$drop/Contents/MacOS/pulse"
cp "$root/Info.plist" "$app/Contents/Info.plist"
cp "$root/PulseDrop-Info.plist" "$drop/Contents/Info.plist"

codesign --force --sign "$identity" "$drop"
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
