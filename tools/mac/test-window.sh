#!/usr/bin/env bash
set -euo pipefail

release=$(realpath "$1")
out=$(realpath "$2")
root=$(pwd)
work=$(mktemp -d /tmp/pulse-window.XXXXXXXX)
trap 'rm -rf "$work"' EXIT

# Build the scenario from a copy so the release manifest remains the source of truth.
if strings "$release" | grep -Fx PULSE_MAC_SCENARIO > /dev/null; then
    echo "release contains the scenario input" >&2
    exit 1
fi
cp -R "$root/src" "$root/package.lock" "$work/"
sed 's/"-fobjc-arc"/"-fobjc-arc", "-DPULSE_MAC_SCENARIO"/' "$root/package.blood" > "$work/package.blood"
(cd "$work" && blood build --dev -o "$work/pulse-scenario")
strings "$work/pulse-scenario" | grep -Fx PULSE_MAC_SCENARIO > /dev/null

export HOME="$work/home" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
export TMPDIR="$work" SHELL=/bin/zsh
export PULSE_SCENARIO_CONFIG="$XDG_CONFIG_HOME/pulse-terminal/pulse.toml"
export PULSE_MAC_SCENARIO="$root/tools/mac/window.scenario"
mkdir -p "$HOME" "$(dirname "$PULSE_SCENARIO_CONFIG")"
cd "$out"
"$work/pulse-scenario" >window.log 2>&1
for picture in hidden revealed plus-hover tabs tab-hover drag-probe hidden-again pinned panes settings fonts minimum no-border filled fullscreen restored; do
    test -s "$picture.png"
done
grep -Eq '^hidden.png .*hidden=1.*hidden=1.*hidden=1' window.log
grep -Eq '^revealed.png .*hidden=0.*hidden=0.*hidden=0' window.log
grep -Eq '^hidden-again.png .*hidden=1.*hidden=1.*hidden=1' window.log
grep -Eq '^pinned.png .*hidden=0.*hidden=0.*hidden=0' window.log
grep -Eq '^minimum.png window=[^ ]+ 240x140 ' window.log
awk '/^filled.png / {split($3, size, "x"); filled = size[1] >= 800 && size[2] >= 500} END {exit !filled}' window.log
grep -Eq '^fullscreen.png .*fullscreen=1' window.log
grep -Eq '^restored.png .*fullscreen=0' window.log

for pinned in false true; do
    printf 'always_show_bar = %s\n' "$pinned" > "$PULSE_SCENARIO_CONFIG"
    printf 'wait 8500\n' > "$work/idle.scenario"
    PULSE_MAC_SCENARIO="$work/idle.scenario" "$work/pulse-scenario" > "idle-$pinned.log" 2>&1 &
    pid=$!
    sleep 2
    for _ in 1 2 3 4 5; do
        sleep 1
        ps -p "$pid" -o %cpu=,time= >> "idle-$pinned.log"
    done
    wait "$pid"
done
