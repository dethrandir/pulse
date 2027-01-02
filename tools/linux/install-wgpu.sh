#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  x86_64|amd64)
    arch=x86_64
    zip_sha=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a
    so_sha=be0d8270dd9d78e1039eeb413ee21be8a89776a752e56d6b0f57eefbbc2d749c
    ;;
  aarch64|arm64)
    arch=aarch64
    zip_sha=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a
    so_sha=
    ;;
  *)
    echo "usage: $0 <x86_64|aarch64>" >&2
    exit 2
    ;;
esac

version="v29.0.1.1"
mit_sha=c7fea58d1cfe49634cd92e54fc10a9d871f4b275321a4cd8c09e449122caaeb4
apache_sha=a6cba85bc92e0cff7a450b1d873c0eaa2e9fc96bf472df0247a26bec77bf3ff9

dest="${WGPU_DIR:-${RUNNER_TEMP:-/tmp}/wgpu}"
archive="wgpu-linux-$arch-release.zip"
rm -rf "$dest"
mkdir -p "$dest/licenses"
cd "$dest"

curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' --tlsv1.2 \
  --output "$archive" "https://github.com/gfx-rs/wgpu-native/releases/download/$version/$archive"
printf '%s  %s\n' "$zip_sha" "$archive" | sha256sum -c
unzip -q "$archive"
rm -f "$archive"

if [ -n "$so_sha" ]; then
  printf '%s  %s\n' "$so_sha" "lib/libwgpu_native.so" | sha256sum -c
fi

curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' --tlsv1.2 \
  --output "licenses/LICENSE.MIT" "https://raw.githubusercontent.com/gfx-rs/wgpu-native/$version/LICENSE.MIT"
curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' --tlsv1.2 \
  --output "licenses/LICENSE.APACHE" "https://raw.githubusercontent.com/gfx-rs/wgpu-native/$version/LICENSE.APACHE"
printf '%s  %s\n' "$mit_sha" "licenses/LICENSE.MIT" | sha256sum -c
printf '%s  %s\n' "$apache_sha" "licenses/LICENSE.APACHE" | sha256sum -c

test -f include/webgpu/webgpu.h
test -f include/webgpu/wgpu.h
test -f lib/libwgpu_native.so
ls -lh lib/libwgpu_native.so

if [ "${WGPU_INSTALL_SYSTEM:-0}" = "1" ]; then
  sudo mkdir -p /usr/local/include/webgpu /usr/local/lib
  sudo cp -f include/webgpu/webgpu.h include/webgpu/wgpu.h /usr/local/include/webgpu/
  sudo cp -f lib/libwgpu_native.so /usr/local/lib/
  sudo chmod 755 /usr/local/lib/libwgpu_native.so
  sudo ldconfig
fi

if [ -n "${GITHUB_ENV:-}" ]; then
  printf 'WGPU_DIR=%s\n' "$dest" >> "$GITHUB_ENV"
fi
