#!/usr/bin/env bash
set -euo pipefail

case "$1" in
  macos-arm64) sha=67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1 ;;
  linux-x86_64) sha=6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b ;;
  *) exit 2 ;;
esac

archive="blood-0.0.28-$1.tar.gz"
mkdir -p "$RUNNER_TEMP/blood"
cd "$RUNNER_TEMP/blood"
curl --fail --location --retry 3 --output "$archive" "https://github.com/anomalyco/blood/releases/download/v0.0.28/$archive"
printf '%s  %s\n' "$sha" "$archive" | shasum -a 256 -c
tar -xzf "$archive"
./blood --version
printf '%s\n' "$PWD" >> "$GITHUB_PATH"
