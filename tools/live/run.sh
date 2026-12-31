#!/usr/bin/env bash
# Runs a scenario against a Pulse binary inside a hidden, private KWin session.
# Usage: run.sh <name> <pulse-binary> <scenario.sh>. See README.md.
set -u

die() { echo "run.sh: $*" >&2; exit 2; }
[ $# -eq 3 ] || die "usage: run.sh <name> <pulse-binary> <scenario.sh>"
name=$1
[[ $name =~ ^[A-Za-z0-9_-]{1,32}$ ]] || die "name must be 1-32 of A-Z a-z 0-9 _ -"
bin=$(realpath -e -- "$2" 2>/dev/null) && [ -x "$bin" ] || die "not an executable: $2"
scenario=$(realpath -e -- "$3" 2>/dev/null) || die "no scenario: $3"
here=$(dirname -- "$(realpath -e -- "${BASH_SOURCE[0]}")")
for tool in kwin_wayland dbus-run-session kdotool spectacle wayland-scanner zsh timeout; do
    command -v "$tool" >/dev/null || die "missing: $tool"
done

cache=${XDG_CACHE_HOME:-$HOME/.cache}/pulse-live
out=${PULSE_LIVE_OUT:-$cache}/$name
rt=/run/user/$(id -u)/pt-$name
timeout_s=${PT_TIMEOUT:-45}

# The fake input tool is built once per source version; the rename makes parallel builds safe.
build=$cache/.fake/$(cat "$here/fake.c" "$here/fake-input.xml" | sha256sum | cut -c1-12)
if [ ! -x "$build/fake" ]; then
    mkdir -p "$build" || die "cannot create $build"
    tmp=$(mktemp -d "$build/tmp.XXXXXX") || die "mktemp failed"
    wayland-scanner client-header "$here/fake-input.xml" "$tmp/fake-input.h" &&
        wayland-scanner private-code "$here/fake-input.xml" "$tmp/protocol.c" &&
        "${PT_CC:-$(PATH=/usr/bin:$PATH command -v cc)}" -I"$tmp" "$here/fake.c" "$tmp/protocol.c" -lwayland-client -lm -o "$tmp/fake" &&
        mv -f "$tmp/fake" "$build/fake"
    rm -rf "$tmp"
    [ -x "$build/fake" ] || die "could not build the fake input tool"
fi

# Every process of this run inherits the marker, so cleanup never has to match by program name.
marked() {
    local p
    for p in /proc/[0-9]*; do
        { tr '\0' '\n' <"$p/environ" | grep -qxF "PULSE_LIVE_RUN=$1"; } 2>/dev/null && echo "${p#/proc/}"
    done
}
reap() {
    local pids
    pids=$(marked "$1")
    [ -n "$pids" ] || return 0
    kill $pids 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.1
        pids=$(marked "$1")
        [ -n "$pids" ] || return 0
    done
    kill -9 $pids 2>/dev/null
    sleep 0.2
}

# mkdir is the lock on the name. A directory whose owner is gone is a crashed run.
if ! mkdir -m 700 "$rt" 2>/dev/null; then
    read -r owner old 2>/dev/null <"$rt/owner" || die "$rt exists without an owner; is '$name' just starting?"
    kill -0 "$owner" 2>/dev/null && die "'$name' is already running (pid $owner)"
    reap "$old"
    rm -rf "$rt"
    mkdir -m 700 "$rt" || die "cannot create $rt"
fi
marker=$name.$$.$RANDOM$RANDOM
echo "$$ $marker" >"$rt/owner"
cleanup() {
    trap '' INT TERM HUP
    reap "$marker"
    rm -rf "$rt" 2>/dev/null || { sleep 0.5; rm -rf "$rt"; }
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

rm -rf "$out"
home=$rt/home
mkdir -p "$out" "$home/.config" "$rt/bin" || die "cannot prepare $out"
cat >"$home/.zshrc" <<'Z'
PROMPT='$ ' RPROMPT=
unset HISTFILE
Z
# A known layout, so that 't TEXT' types what it says.
printf '[Layout]\nUse=true\nLayoutList=us\n' >"$home/.config/kxkbrc"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\n' "$out/xdg-open.log" >"$rt/bin/xdg-open"
chmod +x "$rt/bin/xdg-open"
# No service directories: nothing (portals, the real notification daemon) can be activated.
cat >"$rt/bus.conf" <<B
<busconfig>
  <type>session</type>
  <listen>unix:path=$rt/bus</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
B

# env -i keeps the real desktop's display, bus and HOME out of the session.
env -i \
    PATH="$rt/bin:/usr/local/bin:/usr/bin:/bin${PT_PATH:+:$PT_PATH}" \
    HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_RUNTIME_DIR="$rt" \
    SHELL="$(command -v zsh)" LANG="${PT_LANG:-C.UTF-8}" USER=user LOGNAME=user GTK_A11Y=none \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    PULSE_EFFECT_SLOW="${PULSE_EFFECT_SLOW:-}" \
    PULSE_LIVE_RUN="$marker" PT_OUT="$out" PT_BIN="$bin" PT_SCENARIO="$scenario" PT_HERE="$here" \
    F="$build/fake" PT_WIDTH="${PT_WIDTH:-1280}" PT_HEIGHT="${PT_HEIGHT:-800}" PT_ARGS="${PT_ARGS:-}" PT_OUTPUTS="${PT_OUTPUTS:-1}" \
    timeout -k 3 "$timeout_s" dbus-run-session --config-file="$rt/bus.conf" -- \
    bash "$here/session.sh" </dev/null 2>"$out/session.log" &
wait $!
status=$?

[ $status -eq 124 ] || [ $status -eq 137 ] && echo "run.sh: timed out after ${timeout_s}s" >&2
[ $status -eq 0 ] || echo "run.sh: failed ($status), see $out/session.log and $out/pulse.log" >&2
echo "output: $out"
exit $status
