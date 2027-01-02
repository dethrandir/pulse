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

name="pulse-macos-arm64.tar.gz"
archive="$out/$name"
checksum="$archive.sha256"

if [ ! -f "$binary" ] || [ ! -x "$binary" ]; then
    echo "package.sh: $binary is not an executable file" >&2
    exit 1
fi

archs=$(lipo -archs "$binary")
if [ "$archs" != "arm64" ]; then
    echo "package.sh: expected arm64 binary, got '$archs'" >&2
    exit 1
fi

stage=$(mktemp -d "${TMPDIR:-/tmp}/pulse-package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

bash "$root/bundle.sh" "$binary" "$stage" "$identity"
cp "$repo/LICENSE" "$stage/LICENSE"

# Check the packaged binary for build-host paths or user names.
packaged_bin="$stage/Pulse.app/Contents/MacOS/pulse"
leaks=$(strings "$packaged_bin" | grep -E '/Users/|/home/|/private/var/folders/|/var/folders/' || true)
for var in HOME RUNNER_TEMP GITHUB_WORKSPACE; do
    val=${!var:-}
    if [ "${#val}" -gt 1 ]; then
        hit=$(strings "$packaged_bin" | grep -F -- "$val" || true)
        [ -n "$hit" ] && leaks+=$'\n'"$var: $hit"
    fi
done
if [ "${#repo}" -gt 1 ]; then
    hit=$(strings "$packaged_bin" | grep -F -- "$repo" || true)
    [ -n "$hit" ] && leaks+=$'\n'"repo: $hit"
fi
if [ -n "$leaks" ]; then
    echo "package.sh: build path found in binary strings:" >&2
    printf '%s\n' "$leaks" | sed '/^$/d' | head -n 30 >&2
    exit 1
fi

rm -f "$archive" "$checksum"
# COPYFILE_DISABLE and --no-mac-metadata keep AppleDouble (._*) entries out of the archive.
COPYFILE_DISABLE=1 tar \
    --no-xattrs \
    --no-mac-metadata \
    --uid 0 --gid 0 \
    --uname root --gname wheel \
    -C "$stage" \
    -cf - \
    Pulse.app LICENSE | gzip -n > "$archive"

# Verify archive contents and normalized ownership.
listing=$(tar -tzvf "$archive")
if printf '%s\n' "$listing" | grep -E '(^|/)\._|(^|/)\.DS_Store$'; then
    echo "package.sh: archive contains macOS metadata files" >&2
    exit 1
fi
bad_owner=$(printf '%s\n' "$listing" | awk '$3 != "root" || $4 != "wheel" { print }' || true)
if [ -n "$bad_owner" ]; then
    echo "package.sh: archive contains non-normalized owner/group:" >&2
    printf '%s\n' "$bad_owner" | head -n 20 >&2
    exit 1
fi
for required in \
    "Pulse.app/Contents/Info.plist" \
    "Pulse.app/Contents/MacOS/pulse" \
    "Pulse.app/Contents/Resources/Pulse.icns" \
    "Pulse.app/Contents/Resources/LICENSE" \
    "Pulse.app/Contents/Resources/fonts/PulseSymbols-Regular.ttf" \
    "Pulse.app/Contents/Resources/fonts/THIRD_PARTY_NOTICES.md" \
    "Pulse.app/Contents/Resources/fonts/licenses/sil-ofl-1.1.txt" \
    "Pulse.app/Contents/Resources/fonts/licenses/apache-2.0.txt" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Info.plist" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/MacOS/pulse" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/Pulse.icns" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/LICENSE" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/fonts/PulseSymbols-Regular.ttf" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/fonts/THIRD_PARTY_NOTICES.md" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/fonts/licenses/sil-ofl-1.1.txt" \
    "Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/fonts/licenses/apache-2.0.txt" \
    "LICENSE"; do
    if ! printf '%s\n' "$listing" | grep -qF -- "$required"; then
        echo "package.sh: archive missing $required" >&2
        exit 1
    fi
done

(cd "$out" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
ls -lh "$archive" "$checksum"
