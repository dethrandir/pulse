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

for shell in zsh bash; do
    shell_home="$work/$shell-home"
    mkdir -p "$shell_home"
    if [ "$shell" = zsh ]; then
        for startup in zshenv zprofile zshrc zlogin; do
            printf '[ -z "${__BLOOD_TERM_INTEGRATION:-}" ] && printf "%%s\\n" %s >> "$HOME/profile-order"\n' \
                "$startup" > "$shell_home/.$startup"
        done
        printf 'typeset PULSE_PROFILE_GLOBAL=kept\n' >> "$shell_home/.zprofile"
        printf '[ "$PULSE_PROFILE_GLOBAL" = kept ] && printf "global typeset\\n" >> "$HOME/profile-order"\n' >> "$shell_home/.zlogin"
    else
        printf '[ -z "${__BLOOD_TERM_INTEGRATION:-}" ] && printf "bash_profile\\n" >> "$HOME/profile-order"\n' \
            > "$shell_home/.bash_profile"
    fi
    shell_out="$out/$shell-input"
    mkdir -p "$shell_out"
    (
        cd "$shell_out"
        # The terminal starts its own PTY in HOME, so write evidence there.
        env -i HOME="$work/$shell-home" SHELL="/bin/$shell" TMPDIR="$work" \
            PULSE_MAC_SCENARIO="$root/tools/mac/input.scenario" "$work/pulse-scenario" > input.log 2>&1
    )
    cp "$shell_home/startup" "$shell_home/input-bytes" "$shell_home/profile-order" "$shell_out/"
    cp "$shell_home/history" "$shell_out/"
    if [ "$shell" = zsh ]; then
        printf '%s\n' zshenv zprofile zshrc zlogin 'global typeset' | diff - "$shell_out/profile-order"
    else
        grep -Fx bash_profile "$shell_out/profile-order"
    fi
    grep -Eq '^[[:alnum:]_.-]*UTF-8$' "$shell_out/startup"
    grep -Fx "$(realpath "$work/$shell-home")" "$shell_out/startup"
    grep -Eq '(^|:)/usr/bin:/bin(:|$)' "$shell_out/startup"
    grep -Eq 'interrupted:13[0-9]' "$shell_out/startup"
    grep -Fx pasted "$shell_out/startup"
    grep -Fx 'new_pane = "shift+super+u"' "$work/$shell-home/.config/pulse-terminal/pulse.toml"
    grep -Eq '^[[:space:]]*40[[:space:]]+1b[[:space:]]+71[[:space:]]*$' "$shell_out/input-bytes"
    for picture in close-question input-settings recorded-key quit-question; do
        test -s "$shell_out/$picture.png"
    done
done
grep -F '_pulse_line_init' "$out/zsh-input/startup"
grep -Fx "history:$work/zsh-home/.zsh_history" "$out/zsh-input/history"
grep -F '__blood_term_arm' "$out/bash-input/startup"
grep -Fx '#close_pane = "cmd+w"' "$work/zsh-home/.config/pulse-terminal/pulse.toml"

option_home="$work/option-home"
option_out="$out/option-input"
mkdir -p "$option_home/.config/pulse-terminal" "$option_home/real-zdotdir" "$option_out"
printf 'export ZDOTDIR="$HOME/real-zdotdir"\n' > "$option_home/.zshenv"
cat > "$option_home/real-zdotdir/.zlogin" <<'ZLOGIN'
/bin/sh -c 'printf "%s\n" "$ZDOTDIR"' > zdotdir-child
ZLOGIN
printf 'option_as_alt = "left"\n[keys]\nclose_pane = "ctrl+g"\n' > "$option_home/.config/pulse-terminal/pulse.toml"
(
    cd "$option_out"
    env -i HOME="$option_home" SHELL=/bin/zsh TMPDIR="$work" \
        PULSE_MAC_SCENARIO="$root/tools/mac/option.scenario" "$work/pulse-scenario" > option.log 2>&1
)
cp "$option_home/option-bytes" "$option_home/zdotdir-child" "$option_out/"
grep -Fx "$option_home/real-zdotdir" "$option_out/zdotdir-child"
grep -Eq '^[[:space:]]*40[[:space:]]+1b[[:space:]]+71[[:space:]]*$' "$option_out/option-bytes"
test -s "$option_out/option.png"
test ! -e "$option_out/control-binding-missed.png"

app="$work/PulseNotification.app"
mkdir -p "$app/Contents/MacOS"
cp "$work/pulse-scenario" "$app/Contents/MacOS/pulse"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>pulse</string>
<key>CFBundleIdentifier</key><string>io.github.dethrandir.pulse.ci</string>
<key>CFBundleName</key><string>Pulse CI</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
for mode in bundled unbundled; do
    notify_home="$work/$mode-home"
    notify_out="$out/$mode-notification"
    mkdir -p "$notify_home" "$notify_out"
    app_bin="$work/pulse-scenario"
    if [ "$mode" = bundled ]; then app_bin="$app/Contents/MacOS/pulse"; fi
    (
        cd "$notify_out"
        env -i HOME="$notify_home" SHELL=/bin/zsh TMPDIR="$work" \
            PULSE_MAC_SCENARIO="$root/tools/mac/notification.scenario" "$app_bin" > notification.log 2>&1
    )
    grep -Fx notified "$notify_home/notification-status"
    test -s "$notify_out/notification.png"
done

close_home="$work/close-home"
close_out="$out/close-input"
mkdir -p "$close_home" "$close_out"
(
    cd "$close_out"
    env -i HOME="$close_home" SHELL=/bin/zsh TMPDIR="$work" \
        PULSE_MAC_SCENARIO="$root/tools/mac/close.scenario" "$work/pulse-scenario" > close.log 2>&1
)
cp "$close_home/close-status" "$close_out/"
grep -Fx 'idle pane closed' "$close_out/close-status"
grep -Fx 'busy pane closed' "$close_out/close-status"
test -s "$close_out/accept-close.png"
test -s "$close_out/accept-quit.png"
test ! -e "$close_out/unexpected.png"
