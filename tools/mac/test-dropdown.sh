#!/usr/bin/env bash
set -euo pipefail

release=$(realpath "$1")
out=$(realpath "$2")
root=$(pwd)
work=$(mktemp -d /tmp/pulse-dropdown.XXXXXXXX)
pids=()
cleanup() {
    for pid in "${pids[@]:-}"; do
        [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
    done
    rm -rf "$work"
}
trap cleanup EXIT

if strings "$release" | grep -Fx PULSE_MAC_SCENARIO > /dev/null; then
    echo "release contains the scenario input" >&2
    exit 1
fi

cp -R "$root/src" "$root/package.lock" "$work/"
sed 's/"-fobjc-arc"/"-fobjc-arc", "-DPULSE_MAC_SCENARIO"/' "$root/package.blood" > "$work/package.blood"
(cd "$work" && blood build --dev -o "$work/pulse-scenario")
strings "$work/pulse-scenario" | grep -Fx PULSE_MAC_SCENARIO > /dev/null

# Assemble Pulse.app + nested PulseDrop.app using the real bundling script.
bash "$root/tools/mac/bundle.sh" "$work/pulse-scenario" "$work/bundles"
app="$work/bundles/Pulse.app"
drop="$app/Contents/Library/LoginItems/PulseDrop.app"
test -x "$app/Contents/MacOS/pulse"
test -x "$drop/Contents/MacOS/pulse"
codesign --verify --deep --strict "$app"

# Verify identities and LSUIElement in the plists.
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" | grep -Fx 'io.github.dethrandir.pulse'
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$drop/Contents/Info.plist" | grep -Fx 'io.github.dethrandir.pulse.drop'
/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$drop/Contents/Info.plist" | grep -Fx 'true'

# Verify --autostart status outside and inside the bundle.
mkdir -p "$out"
"$release" --autostart status > "$out/autostart-unbundled.log" 2>&1
grep -Fi 'unavailable' "$out/autostart-unbundled.log"
"$app/Contents/MacOS/pulse" --autostart status > "$out/autostart-bundled.log" 2>&1
grep -Eq '^(off|on|needs approval in System Settings)$' "$out/autostart-bundled.log"
"$app/Contents/MacOS/pulse" --autostart off >> "$out/autostart-bundled.log" 2>&1
# Probe raw SMAppService.status from inside Pulse.app (may return NotFound for unregistered ad-hoc bundles in /tmp).
cat > "$work/autostart.scenario" <<'SCENARIO'
autostart-info
SCENARIO
auto_home="$work/auto-home"
mkdir -p "$auto_home"
env HOME="$auto_home" TMPDIR="$work" SHELL=/bin/zsh \
    PULSE_MAC_SCENARIO="$work/autostart.scenario" \
    "$app/Contents/MacOS/pulse" >> "$out/autostart-bundled.log" 2>&1 || true

# 1) Scenario run inside PulseDrop.app: placement, sizes, pin/unpin, blur, hotkey event, conflict, live change.
drop_home="$work/drop-home"
drop_cfg="$drop_home/.config/pulse-terminal/pulse.toml"
mkdir -p "$(dirname "$drop_cfg")"
printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = 90\nheight = 50\nhotkey = "ctrl+`"\n' > "$drop_cfg"
uid=$(id -u)
status_file="$work/pulse-$uid/drop-down-mac.hotkey"

(
    cd "$out"
    env HOME="$drop_home" TMPDIR="$work" SHELL=/bin/zsh \
        PULSE_SCENARIO_CONFIG="$drop_cfg" \
        PULSE_SCENARIO_STATUS="$status_file" \
        PULSE_MAC_SCENARIO="$root/tools/mac/dropdown.scenario" \
        "$drop/Contents/MacOS/pulse" --drop-down > dropdown.log 2>&1
)

grep -Fx 'kept' "$drop_home/drop-survived"
grep -Eq '^drop-info label=shown-default bundle=io\.github\.dethrandir\.pulse\.drop policy=1 visible=1 .* shadow=0 bg_hidden=1 .* topGap=0\.0 ' "$out/dropdown.log"
grep -Eq '^drop-info label=hidden-after-hotkey .* visible=0 ' "$out/dropdown.log"
grep -Eq '^drop-info label=shown-after-hotkey .* visible=1 ' "$out/dropdown.log"
grep -Eq '^drop-info label=pinned-after-blur .* visible=1 ' "$out/dropdown.log"
grep -Eq '^drop-info label=unpinned-after-blur .* visible=0 ' "$out/dropdown.log"
grep -Eq '^drop-info label=shown-60x35 .* visible=1 .* topGap=0\.0 ' "$out/dropdown.log"
grep -Eq '^hotkey-status label=initial ok ctrl\+`$' "$out/dropdown.log"
grep -Eq '^conflict-lock vk=16 mods=3 status=0$' "$out/dropdown.log"
grep -Eq '^hotkey-status label=conflict error shift\+super\+y	' "$out/dropdown.log"
grep -Eq '^hotkey-status label=live-change ok shift\+super\+u$' "$out/dropdown.log"
for picture in drop-default drop-pinned drop-unpinned drop-60x35 drop-settings drop-hotkey-conflict; do
    test -s "$out/$picture.png"
done

# 2) Toggle from shell with none running, toggle twice, single-instance check, and 10s idle CPU after settle.
cli_home="$work/cli-home"
cli_cfg="$cli_home/.config/pulse-terminal/pulse.toml"
mkdir -p "$(dirname "$cli_cfg")"
printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = 90\nheight = 50\nhotkey = "ctrl+`"\n' > "$cli_cfg"

env HOME="$cli_home" TMPDIR="$work" SHELL=/bin/zsh "$work/pulse-scenario" toggle > "$out/toggle-cli.log" 2>&1
sleep 1
drop_pid=$(pgrep -f "$work/pulse-scenario --drop-down" | head -n 1 || true)
test -n "$drop_pid"
pids+=("$drop_pid")
echo "toggle-1 pid=$drop_pid" >> "$out/toggle-cli.log"

# Launch a second --drop-down --hidden; it must exit quickly without starting another process.
env HOME="$cli_home" TMPDIR="$work" SHELL=/bin/zsh "$work/pulse-scenario" --drop-down --hidden >> "$out/toggle-cli.log" 2>&1
sleep 0.5
drop_count=$(pgrep -f "$work/pulse-scenario --drop-down" | wc -l | tr -d ' ')
echo "after-second-launch count=$drop_count" >> "$out/toggle-cli.log"
test "$drop_count" -eq 1

# Toggle again (hide it), settle for 3s, then measure CPU time delta over 10s.
env HOME="$cli_home" TMPDIR="$work" SHELL=/bin/zsh "$work/pulse-scenario" toggle >> "$out/toggle-cli.log" 2>&1
sleep 3
{
    echo "idle-cpu-hidden pid=$drop_pid"
    ps -p "$drop_pid" -o cputime=,etime=
    sleep 10
    ps -p "$drop_pid" -o cputime=,etime=
} > "$out/drop-idle.log"

# Toggle back on and confirm the same PID stays alive.
env HOME="$cli_home" TMPDIR="$work" SHELL=/bin/zsh "$work/pulse-scenario" toggle >> "$out/toggle-cli.log" 2>&1
sleep 0.5
drop_pid_after=$(pgrep -f "$work/pulse-scenario --drop-down" | head -n 1 || true)
echo "toggle-3 pid=$drop_pid_after" >> "$out/toggle-cli.log"
test "$drop_pid_after" = "$drop_pid"

# Clean up the CLI-launched drop-down cleanly.
kill "$drop_pid" 2>/dev/null || true
wait "$drop_pid" 2>/dev/null || true

# 2b) Compare 10s settled idle loop passes & causes: hidden drop-down (with shell) vs hidden normal window.
cat > "$work/idle-drop.scenario" <<'SCENARIO'
wait 1000
hotkey-event 1
wait 3000
idle-reset
wait 10000
idle-dump hidden-drop
quit
SCENARIO
cat > "$work/idle-normal.scenario" <<'SCENARIO'
wait 1000
hide-window
wait 3000
idle-reset
wait 10000
idle-dump hidden-normal
quit
SCENARIO
idle_home="$work/idle-home"
mkdir -p "$idle_home/.config/pulse-terminal"
printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = 80\nheight = 40\nhotkey = "ctrl+`"\n' > "$idle_home/.config/pulse-terminal/pulse.toml"
env HOME="$idle_home" TMPDIR="$work" SHELL=/bin/zsh \
    PULSE_MAC_SCENARIO="$work/idle-drop.scenario" \
    "$drop/Contents/MacOS/pulse" --drop-down > "$out/idle-causes.log" 2>&1
env HOME="$idle_home" TMPDIR="$work" SHELL=/bin/zsh \
    PULSE_MAC_SCENARIO="$work/idle-normal.scenario" \
    "$app/Contents/MacOS/pulse" >> "$out/idle-causes.log" 2>&1

# 2c) Strict check: bundled Pulse.app auto-starts hidden PulseDrop.app using the runner's real HOME/TMPDIR.
# No PULSE_MAC_SCENARIO is set so this matches real use (and prevents PulseDrop from inheriting a quit scenario).
if [ "${GITHUB_ACTIONS:-}" != true ]; then
    echo "this step replaces the user's Pulse settings and ends running copies, so it only runs on a CI machine" >&2
    exit 1
fi
real_uid=$(id -u)
real_tmp="${TMPDIR:-/tmp}"
real_tmp="${real_tmp%/}"
real_run="$real_tmp/pulse-$real_uid"
real_cfg="$HOME/.config/pulse-terminal/pulse.toml"
had_real_cfg=0
if [ -e "$real_cfg" ]; then
    had_real_cfg=1
    cp "$real_cfg" "$work/real-pulse.toml.bak"
fi
cleanup_real() {
    pkill -f "PulseDrop.app/Contents/MacOS/pulse" 2>/dev/null || true
    pkill -f "Pulse.app/Contents/MacOS/pulse" 2>/dev/null || true
    rm -rf "$real_run"
    if [ "$had_real_cfg" -eq 1 ]; then
        cp "$work/real-pulse.toml.bak" "$real_cfg"
    else
        rm -f "$real_cfg"
    fi
    cleanup
}
trap cleanup_real EXIT

mkdir -p "$(dirname "$real_cfg")"
rm -rf "$real_run"
pkill -f "PulseDrop.app/Contents/MacOS/pulse" 2>/dev/null || true
pkill -f "Pulse.app/Contents/MacOS/pulse" 2>/dev/null || true
printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = 80\nheight = 40\nhotkey = "ctrl+`"\n' > "$real_cfg"

{
    echo "=== helper-autostart strict test ==="
    # 1) Start Pulse.app; helper must start hidden and register ctrl+`.
    "$app/Contents/MacOS/pulse" >"$work/main1.out" 2>"$work/main1.err" &
    main1_pid=$!
    helper_pid=""
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.5
        helper_pid=$(pgrep -f "PulseDrop.app/Contents/MacOS/pulse --drop-down --hidden" | head -n 1 || true)
        if [ -n "$helper_pid" ] && [ -S "$real_run/drop-down-mac.ctl" ] && [ -f "$real_run/drop-down-mac.hotkey" ]; then
            break
        fi
    done
    echo "main1_pid=$main1_pid helper_pid=${helper_pid:-MISSING}"
    ps aux | grep -i '[p]ulse' || true
    test -n "$helper_pid"
    test -S "$real_run/drop-down-mac.ctl"
    grep -Fx 'ok ctrl+`' "$real_run/drop-down-mac.hotkey"
    helper_count=$(pgrep -f "PulseDrop.app/Contents/MacOS/pulse" | wc -l | tr -d ' ')
    echo "after-first-main count=$helper_count"
    test "$helper_count" -eq 1

    # 2) Start a second Pulse.app; still only one helper with the same PID.
    "$app/Contents/MacOS/pulse" >"$work/main2.out" 2>"$work/main2.err" &
    main2_pid=$!
    sleep 2
    helper_count2=$(pgrep -f "PulseDrop.app/Contents/MacOS/pulse" | wc -l | tr -d ' ')
    helper_pid2=$(pgrep -f "PulseDrop.app/Contents/MacOS/pulse" | head -n 1)
    echo "after-second-main count=$helper_count2 pid=$helper_pid2"
    test "$helper_count2" -eq 1
    test "$helper_pid2" = "$helper_pid"

    # 3) Quit both Pulse.app processes; helper must stay alive and answer pulse toggle.
    kill "$main1_pid" "$main2_pid" 2>/dev/null || true
    wait "$main1_pid" "$main2_pid" 2>/dev/null || true
    sleep 0.5
    "$app/Contents/MacOS/pulse" toggle
    sleep 0.5
    helper_pid3=$(pgrep -f "PulseDrop.app/Contents/MacOS/pulse" | head -n 1)
    echo "after-main-quit-toggle pid=$helper_pid3"
    test "$helper_pid3" = "$helper_pid"
    "$app/Contents/MacOS/pulse" toggle
    sleep 0.5

    # Stop helper cleanly before testing enabled = false.
    kill "$helper_pid" 2>/dev/null || true
    for _ in 1 2 3 4 5 6; do
        pgrep -f "PulseDrop.app/Contents/MacOS/pulse" >/dev/null 2>&1 || break
        sleep 0.5
    done
    rm -rf "$real_run"

    # 4) With enabled = false, Pulse.app must NOT start PulseDrop.app.
    printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = false\nwidth = 80\nheight = 40\nhotkey = "ctrl+`"\n' > "$real_cfg"
    "$app/Contents/MacOS/pulse" >"$work/main3.out" 2>"$work/main3.err" &
    main3_pid=$!
    sleep 2.5
    if pgrep -f "PulseDrop.app/Contents/MacOS/pulse" >/dev/null 2>&1; then
        echo "enabled-false FAILED: helper started"
        ps aux | grep -i '[p]ulse' || true
        exit 1
    fi
    echo "enabled-false count=0"
    test ! -e "$real_run/drop-down-mac.ctl"
    kill "$main3_pid" 2>/dev/null || true
    wait "$main3_pid" 2>/dev/null || true
    echo "helper-autostart strict checks PASSED"
} > "$out/helper-autostart.log" 2>&1

trap cleanup EXIT
rm -rf "$real_run"
if [ "$had_real_cfg" -eq 1 ]; then
    cp "$work/real-pulse.toml.bak" "$real_cfg"
else
    rm -f "$real_cfg"
fi

# 3) Focus return: launch Pulse.app as the frontmost regular app, then show and hide PulseDrop.app.
open --stdout "$out/main-app.log" --stderr "$out/main-app.err" "$app"
sleep 1.5
main_pid=$(pgrep -f "$app/Contents/MacOS/pulse" | head -n 1 || true)
if [ -n "$main_pid" ]; then pids+=("$main_pid"); fi
cat > "$work/focus.scenario" <<'SCENARIO'
wait 400
drop-info focus-before-hide
hotkey-event 1
wait 600
drop-info focus-after-hide
quit
SCENARIO
focus_home="$work/focus-home"
mkdir -p "$focus_home/.config/pulse-terminal"
printf 'always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = 80\nheight = 40\nhotkey = "ctrl+`"\n' > "$focus_home/.config/pulse-terminal/pulse.toml"
env HOME="$focus_home" TMPDIR="$work" SHELL=/bin/zsh \
    PULSE_MAC_SCENARIO="$work/focus.scenario" \
    "$drop/Contents/MacOS/pulse" --drop-down > "$out/focus-return.log" 2>&1
echo "main-app pid=${main_pid:-none}" >> "$out/focus-return.log"
grep -Eq '^drop-info label=focus-before-hide bundle=io\.github\.dethrandir\.pulse\.drop policy=1 visible=1 ' "$out/focus-return.log"
grep -Eq '^drop-info label=focus-after-hide .* visible=0 .* frontBundle=io\.github\.dethrandir\.pulse$' "$out/focus-return.log"
if [ -n "$main_pid" ]; then
    kill "$main_pid" 2>/dev/null || true
    wait "$main_pid" 2>/dev/null || true
fi
