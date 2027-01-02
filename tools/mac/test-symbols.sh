#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "usage: $0 <pulse-release-binary> <artifacts-dir>" >&2
    exit 2
fi

release=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/pulse-symbols.XXXXXX")
trap 'rm -rf "$work"' EXIT

# Build a scenario binary from a copy so the release manifest stays untouched.
cp -R "$root/src" "$root/package.lock" "$work/"
sed 's/"-fobjc-arc"/"-fobjc-arc", "-DPULSE_MAC_SCENARIO"/' "$root/package.blood" > "$work/package.blood"
(cd "$work" && blood build --dev -o "$work/pulse-scenario")

# Create a minimal 2-glyph test font (U+0041 'A' and U+E0A0, UserNerdTest-Regular) with no
# fontTools dependency on the runner, to verify user font priority over the bundled fallback.
base64 -d > "$work/UserNerdTest.ttf" <<'B64'
AAEAAAAKAIAAAwAgT1MvMkE5MjwAAAEoAAAAYGNtYXDBECA/AAABkAAAADxnbHlmNTqldgAAAdQAAABOaGVhZCTdpZwAAACsAAAANmhoZWEFegHEAAAA5AAAACRobXR4AooAlgAAAYgAAAAIbG9jYQAaADQAAAHMAAAACG1heHAABQAGAAABCAAAACBuYW1ltZi2tQAAAiQAAADDcG9zdM9zzs8AAALoAAAAMgABAAAAAQAA0nZP9F8PPPUAAwPoAAAAAOG3sQAAAAAA4bexAAAyAAACJgK8AAAAAwACAAAAAAAAAAEAAAMg/zgAAAJYADIAMgImAAEAAAAAAAAAAAAAAAAAAAABAAEAAAADAAQAAQAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAwJYAZAABQAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABEAAAAAAAAAAAAAAAPz8/PwAAAEHgoAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAACWAAyADIAZAAAAAIAAAADAAAAFAADAAEAAAAUAAQAKAAAAAYABAABAAIAQeCg//8AAABB4KD////AH2IAAQAAAAAAAAAAAA0AGgAnAAEAMgAAAcICvAADAAAzIREhMgGQ/nACvAAAAQAyAAACJgK8AAMAADMhESEyAfT+DAK8AAABAGQAAAH0ArwAAwAAMyERIWQBkP5wArwAAAAAAAAGAE4AAQAAAAAAAQAMAAAAAQAAAAAAAgAHAAwAAQAAAAAABgAUABMAAwABBAkAAQAYACcAAwABBAkAAgAOAD8AAwABBAkABgAoAE1Vc2VyTmVyZFRlc3RSZWd1bGFyVXNlck5lcmRUZXN0LVJlZ3VsYXIAVQBzAGUAcgBOAGUAcgBkAFQAZQBzAHQAUgBlAGcAdQBsAGEAcgBVAHMAZQByAE4AZQByAGQAVABlAHMAdAAtAFIAZQBnAHUAbABhAHIAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAAACQBAglwbF9icmFuY2gAAA==
B64

# Package a real Pulse.app (with nested PulseDrop.app) to verify both bundles carry their own fonts.
bash "$root/tools/mac/bundle.sh" "$work/pulse-scenario" "$work/bundle" -
app_bin="$work/bundle/Pulse.app/Contents/MacOS/pulse"
drop_bin="$work/bundle/Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/MacOS/pulse"

# Verify font files and license texts exist inside both bundles.
for res in "$work/bundle/Pulse.app/Contents/Resources/fonts" \
           "$work/bundle/Pulse.app/Contents/Library/LoginItems/PulseDrop.app/Contents/Resources/fonts"; do
    test -s "$res/PulseSymbols-Regular.ttf"
    test -s "$res/THIRD_PARTY_NOTICES.md"
    test -s "$res/licenses/sil-ofl-1.1.txt"
    test -s "$res/licenses/apache-2.0.txt"
    test -s "$res/licenses/codicons-cc-by-4.0.txt"
done

export HOME="$work/home"
export XDG_CONFIG_HOME="$work/config"
export XDG_CACHE_HOME="$work/cache"
export TMPDIR="$work"
export SHELL=/bin/zsh
export PULSE_SCENARIO_CONFIG="$XDG_CONFIG_HOME/pulse-terminal/pulse.toml"
mkdir -p "$HOME" "$(dirname "$PULSE_SCENARIO_CONFIG")"
printf 'always_show_bar = true\nborder = true\nfont = "Menlo"\nfont_size = 14\n' > "$PULSE_SCENARIO_CONFIG"

check_included_log() {
    local logfile=$1
    local label=$2
    local bad=0
    while IFS= read -r line; do
        local glyph font
        glyph=$(printf '%s\n' "$line" | sed -n 's/.*glyph=\([0-9]*\).*/\1/p')
        font=$(printf '%s\n' "$line" | sed -n 's/.*font=\(.*\)$/\1/p')
        if [ "$glyph" = "0" ] || [ "$font" != "PulseSymbols-Regular" ]; then
            bad=1
        fi
    done < <(grep -E "^sym-check label=$label kind=(inc|p10k) " "$logfile")
    local count
    count=$(grep -cE "^sym-check label=$label kind=(inc|p10k) " "$logfile" || true)
    if [ "$count" -lt 20 ]; then
        echo "expected >= 20 included/p10k checks for $label, got $count" >&2
        return 1
    fi
    return "$bad"
}

check_negative_log() {
    local logfile=$1
    local label=$2
    if grep -E "^sym-check label=$label kind=neg " "$logfile" | grep -F "font=PulseSymbols-Regular"; then
        echo "negative codepoint unexpectedly resolved to PulseSymbols-Regular in $label" >&2
        return 1
    fi
}

# 1. Bundled Pulse.app check + 1x/2x renders + live Pulse window at 14pt and 20pt.
cat > "$work/bundled.scenario" <<EOF
wait 600
symbols-check bundled
symbols-render $out/symbols-1x.png 1 14
symbols-render $out/symbols-2x.png 2 14
text printf '\033[38;5;238m\uE0B6\033[48;5;238;97m \uF179 \033[38;5;238;48;5;26m\uE0B0\033[97m \uF07B ~/src/pulse \033[38;5;26;48;5;28m\uE0B0\033[97m \uE0A0 main \uF126 \033[0;38;5;28m\uE0B8\033[0m \uF017 14:02\n'
event 7 0 13 0
text printf '\uE000 \uE0A0 \uE0B0 \uE0B4 \uE0B8 \uE0C0 \uE200 \uE300 \uE5FA \uE700 \uEA60 \uED00 \uEE00 \uF400 \U000F0001\n'
event 7 0 13 0
text printf 'ABC \u015F\u011F\u0130\u0131 \u2500\u2502\u2514 \u28FF \u4E2D \U0001F600\n'
event 7 0 13 0
wait 700
shot $out/pulse-symbols-14pt.png
font-config Menlo 20
wait 900
shot $out/pulse-symbols-20pt.png
quit
EOF

PULSE_MAC_SCENARIO="$work/bundled.scenario" \
PULSE_TEST_USER_FONT="$work/UserNerdTest.ttf" \
    "$app_bin" > "$out/symbols-bundled.log" 2>&1

grep -Eq "^sym-state label=bundled registered=1 bundle=io.github.dethrandir.pulse path=.*/Pulse\.app/Contents/Resources/fonts/PulseSymbols-Regular\.ttf$" "$out/symbols-bundled.log"
check_included_log "$out/symbols-bundled.log" bundled
check_negative_log "$out/symbols-bundled.log" bundled
grep -Eq '^sym-user-pref label=bundled cp=U\+E0A0 glyph=[1-9][0-9]* font=UserNerdTest-Regular$' "$out/symbols-bundled.log"
if grep -E '^sym-url ' "$out/symbols-bundled.log" | grep -E '/Library/Fonts/'; then
    echo "PulseSymbols-Regular.ttf must not be installed in a system/user Fonts folder" >&2
    exit 1
fi
test -s "$out/symbols-1x.png"
test -s "$out/symbols-2x.png"
test -s "$out/pulse-symbols-14pt.png"
test -s "$out/pulse-symbols-20pt.png"

# 2. Failing control: exact same Pulse.app with bundled symbols disabled MUST fail check_included_log.
cat > "$work/control.scenario" <<EOF
wait 600
symbols-check control
symbols-render $out/symbols-control-disabled.png 2 14
quit
EOF

PULSE_DISABLE_BUNDLED_SYMBOLS=1 \
PULSE_MAC_SCENARIO="$work/control.scenario" \
    "$app_bin" > "$out/symbols-control.log" 2>&1

grep -Eq '^sym-state label=control registered=0 ' "$out/symbols-control.log"
if check_included_log "$out/symbols-control.log" control; then
    echo "FAILING CONTROL UNEXPECTEDLY PASSED with bundled font disabled!" >&2
    exit 1
fi
echo "Control passed: bundled-disabled run failed symbol resolution as expected." >> "$out/symbols-control.log"

# 3. Drop-down helper (PulseDrop.app) loads from its own nested Resources/fonts directory.
cat > "$work/drop.scenario" <<EOF
wait 600
symbols-check drop
text printf '\033[38;5;238m\uE0B6\033[48;5;238;97m \uF179 \033[38;5;238;48;5;26m\uE0B0\033[97m \uF07B drop \033[38;5;26;48;5;28m\uE0B0\033[97m \uE0A0 main \033[0;38;5;28m\uE0B8\033[0m \uE000 \uE200 \uE300 \uE5FA \uE700 \uEA60 \uED00 \uEE00 \uF400 \U000F0001\n'
event 7 0 13 0
wait 700
drop-info before-shot
drop-shot $out/pulsedrop-symbols.png
quit
EOF

printf 'always_show_bar = true\nborder = true\nfont = "Menlo"\nfont_size = 14\n[drop_down]\nenabled = true\nwidth = 90\nheight = 45\nhotkey = ""\n' > "$PULSE_SCENARIO_CONFIG"
PULSE_MAC_SCENARIO="$work/drop.scenario" \
    "$drop_bin" --drop-down > "$out/symbols-drop.log" 2>&1

grep -Eq "^sym-state label=drop registered=1 bundle=io.github.dethrandir.pulse.drop path=.*/PulseDrop\.app/Contents/Resources/fonts/PulseSymbols-Regular\.ttf$" "$out/symbols-drop.log"
grep -Eq '^drop-info label=before-shot .* visible=1 ' "$out/symbols-drop.log"
check_included_log "$out/symbols-drop.log" drop
check_negative_log "$out/symbols-drop.log" drop
test -s "$out/pulsedrop-symbols.png"

# 4. Unbundled binary outside any .app bundle:
#    (a) With no font next to binary -> still starts cleanly and falls back to system fonts.
#    (b) With assets/fonts/ next to binary -> picks up the font cleanly.
printf 'always_show_bar = true\nborder = true\nfont = "Menlo"\nfont_size = 14\n' > "$PULSE_SCENARIO_CONFIG"
mkdir -p "$work/unbundled-missing"
cp "$work/pulse-scenario" "$work/unbundled-missing/pulse"
cat > "$work/unbundled-missing.scenario" <<EOF
wait 500
symbols-check missing
quit
EOF
PULSE_MAC_SCENARIO="$work/unbundled-missing.scenario" \
    "$work/unbundled-missing/pulse" > "$out/symbols-unbundled-missing.log" 2>&1
grep -Eq '^sym-state label=missing registered=0 ' "$out/symbols-unbundled-missing.log"

mkdir -p "$work/unbundled-with-font/fonts"
cp "$work/pulse-scenario" "$work/unbundled-with-font/pulse"
cp "$root/assets/fonts/PulseSymbols-Regular.ttf" "$work/unbundled-with-font/fonts/PulseSymbols-Regular.ttf"
cat > "$work/unbundled-with-font.scenario" <<EOF
wait 500
symbols-check unbundled
quit
EOF
PULSE_MAC_SCENARIO="$work/unbundled-with-font.scenario" \
    "$work/unbundled-with-font/pulse" > "$out/symbols-unbundled-present.log" 2>&1
grep -Eq "^sym-state label=unbundled registered=1 .*path=.*/unbundled-with-font/fonts/PulseSymbols-Regular\.ttf$" "$out/symbols-unbundled-present.log"
check_included_log "$out/symbols-unbundled-present.log" unbundled
check_negative_log "$out/symbols-unbundled-present.log" unbundled

echo "All macOS bundled symbol checks passed."
