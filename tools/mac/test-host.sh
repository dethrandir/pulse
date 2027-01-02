#!/usr/bin/env bash
set -euo pipefail

pulse=$1
work=$(mktemp -d /tmp/pulse-test.XXXXXXXX)
trap 'rm -rf "$work"' EXIT

export HOME="$work/home" XDG_CACHE_HOME="$work/cache"
mkdir -p "$HOME" "$work/runtime"
uid=$(id -u)
runtime="$work/runtime/pulse-$uid"
no_window() {
    local status=0
    TMPDIR="$1" "$pulse" notify host-test >"$work/output" 2>&1 || status=$?
    test "$status" = 1
    grep -qx 'pulse: no open window' "$work/output"
}

no_window "$work/runtime/"
test "$(stat -f '%Lp %u' "$runtime")" = "700 $uid"

long="$work/$(printf '%090d' 0)"
mkdir "$long"
no_window "$long"
test ! -e "$long/pulse-$uid"
test "$(stat -f '%Lp %u' "/tmp/pulse-$uid")" = "700 $uid"

mkdir "$work/unsafe" "$work/other"
chmod 755 "$work/other"
ln -s "$work/other" "$work/unsafe/pulse-$uid"
no_window "$work/unsafe"
test "$(stat -f '%Lp' "$work/other")" = 755

ln -s "$pulse" "$work/pulse"
SHELL=/bin/zsh TMPDIR="$work/runtime" "$work/pulse" --shot "$work/pulse.png"
test -s "$work/pulse.png"
test "$(readlink "$XDG_CACHE_HOME/pulse/shell/bin/pulse")" = "$(realpath "$pulse")"
