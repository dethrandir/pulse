#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    echo "usage: $0 <pulse-binary> <output-dir> [sign-identity]" >&2
    exit 2
fi

binary=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
identity=${3:-${PULSE_SIGN_IDENTITY:--}}
root=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$root/../.." && pwd)

version=${PULSE_VERSION:-$(sed -n 's/^[[:space:]]*version:[[:space:]]*"\([^"]*\)".*/\1/p' "$repo/package.blood" | head -n 1)}
if [ -z "$version" ]; then
    echo "bundle.sh: could not read version from $repo/package.blood" >&2
    exit 1
fi
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){1,2}(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "bundle.sh: unexpected version '$version'" >&2
    exit 1
fi

app="$out/Pulse.app"
drop="$app/Contents/Library/LoginItems/PulseDrop.app"

rm -rf "$app"
mkdir -p \
    "$app/Contents/MacOS" \
    "$app/Contents/Resources" \
    "$drop/Contents/MacOS" \
    "$drop/Contents/Resources"

cp "$binary" "$app/Contents/MacOS/pulse"
cp "$binary" "$drop/Contents/MacOS/pulse"
chmod 755 "$app/Contents/MacOS/pulse" "$drop/Contents/MacOS/pulse"

cp "$root/Pulse.icns" "$app/Contents/Resources/Pulse.icns"
cp "$root/Pulse.icns" "$drop/Contents/Resources/Pulse.icns"
cp "$repo/LICENSE" "$app/Contents/Resources/LICENSE"
cp "$repo/LICENSE" "$drop/Contents/Resources/LICENSE"

mkdir -p "$app/Contents/Resources/fonts/licenses" "$drop/Contents/Resources/fonts/licenses"
for target in "$app/Contents/Resources/fonts" "$drop/Contents/Resources/fonts"; do
    cp "$repo/assets/fonts/PulseSymbols-Regular.ttf" "$target/PulseSymbols-Regular.ttf"
    cp "$repo/assets/fonts/THIRD_PARTY_NOTICES.md" "$target/THIRD_PARTY_NOTICES.md"
    cp "$repo/assets/fonts/licenses/"* "$target/licenses/"
done

cp "$root/Info.plist" "$app/Contents/Info.plist"
cp "$root/PulseDrop-Info.plist" "$drop/Contents/Info.plist"

for plist in "$app/Contents/Info.plist" "$drop/Contents/Info.plist"; do
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $version" "$plist"
done

# Strip any extended attributes copied from the build host before signing.
xattr -cr "$app" 2>/dev/null || true

# Sign inside out. Non-ad-hoc identities (e.g. Developer ID) get hardened runtime and timestamps.
sign_args=(--force --sign "$identity")
if [ "$identity" != "-" ]; then
    sign_args+=(--options runtime --timestamp)
fi
codesign "${sign_args[@]}" "$drop"
codesign "${sign_args[@]}" "$app"
codesign --verify --deep --strict "$app"

for plist in "$app/Contents/Info.plist" "$drop/Contents/Info.plist"; do
    short=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
    full=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
    icon=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$plist")
    [ "$short" = "$version" ] && [ "$full" = "$version" ] && [ "$icon" = "Pulse" ]
done
