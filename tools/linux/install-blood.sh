#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  linux-x86_64) sha=6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b ;;
  linux-arm64)  sha=657610f36a2c0b04148a651f2f1308f58ef304e11f2991a4b7e0ad2207db1bce ;;
  *) echo "usage: $0 <linux-x86_64|linux-arm64>" >&2; exit 2 ;;
esac

root="${BLOOD_INSTALL_ROOT:-${RUNNER_TEMP:-/tmp}/blood}"
archive="blood-0.0.28-$1.tar.gz"
mkdir -p "$root"
cd "$root"
curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' --tlsv1.2 \
  --output "$archive" "https://github.com/anomalyco/blood/releases/download/v0.0.28/$archive"
printf '%s  %s\n' "$sha" "$archive" | sha256sum -c
tar -xzf "$archive"
rm -f "$archive"
./blood --version
if [ -n "${GITHUB_PATH:-}" ]; then
  printf '%s\n' "$PWD" >> "$GITHUB_PATH"
fi
if [ -n "${GITHUB_ENV:-}" ]; then
  printf 'BLOOD_DIR=%s\n' "$PWD" >> "$GITHUB_ENV"
fi
