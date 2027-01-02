#!/usr/bin/env bash
# Builds Pulse and installs it for the current user. No root.
set -euo pipefail

usage() {
    cat <<'E'
usage: ./install.sh [--binary FILE] [--no-autostart] | --uninstall

  (no option)     build Pulse and install it
  --binary FILE   install an already built binary instead of building
  --no-autostart  do not start the drop-down hidden at login
  --uninstall     remove what this script installed; settings are kept
E
}

die() { echo "install.sh: $*" >&2; exit 1; }

mode=install
binary=
autostart=yes
while [ $# -gt 0 ]; do
    case $1 in
        --uninstall) mode=uninstall ;;
        --no-autostart) autostart=no ;;
        --binary) [ $# -ge 2 ] || die "--binary needs a file"; binary=$2; shift ;;
        -h | --help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done

[ "${HOME:-}" ] || die "HOME is not set"
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# The XDG spec ignores a relative XDG_DATA_HOME.
case ${XDG_DATA_HOME:-} in
    /*) data=$XDG_DATA_HOME ;;
    *) data=$HOME/.local/share ;;
esac
case ${XDG_CONFIG_HOME:-} in
    /*) config=$XDG_CONFIG_HOME ;;
    *) config=$HOME/.config ;;
esac
bin=$HOME/.local/bin/pulse
entry=$data/applications/pulse.desktop
icon=$data/icons/hicolor/scalable/apps/pulse.svg
# The drop-down: what a key is bound to, and its hidden start at login.
toggle=$data/applications/pulse-toggle.desktop
login=$config/autostart/pulse-drop-down.desktop
# What we installed, as "sha256  path" lines, so nothing else is ever replaced or removed.
record=$data/pulse-terminal/installed

sum_of() { sha256sum -- "$1" | cut -d' ' -f1; }

# True when the file at $1 is exactly one this script put there.
ours() {
    [ -f "$1" ] && [ ! -L "$1" ] && [ -f "$record" ] &&
        grep -qxF -- "$(sum_of "$1")  $1" "$record"
}

refresh_menu() {
    # Only nudges caches; the desktop also notices the files by itself.
    [ -d "$data/icons/hicolor" ] && touch "$data/icons/hicolor"
    if command -v kbuildsycoca6 >/dev/null; then kbuildsycoca6 >/dev/null 2>&1 || true; fi
}

if [ "$mode" = uninstall ]; then
    [ -f "$record" ] || die "nothing to remove, $record does not exist"
    for f in "$bin" "$entry" "$icon" "$toggle" "$login"; do
        if ours "$f"; then
            rm -f -- "$f"
            echo "removed $f"
        elif [ -e "$f" ] || [ -L "$f" ]; then
            echo "kept $f: it is not the file this script installed"
        fi
    done
    rm -f -- "$record"
    rmdir -- "$data/pulse-terminal" 2>/dev/null || true
    refresh_menu
    echo "Your settings in $config/pulse-terminal are kept."
    exit 0
fi

case $bin in
    *[\"\`\$\\]*) die "the path $bin cannot be written into a desktop entry" ;;
esac

mkdir -p -- "$repo/.blood"
stage=$(mktemp -d "$repo/.blood/install.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT

if [ "$binary" ]; then
    [ -f "$binary" ] && [ -x "$binary" ] || die "$binary is not an executable file"
    cp -- "$binary" "$stage/pulse"
else
    blood=$(command -v blood || true)
    [ "$blood" ] || blood=$HOME/.blood/bin/blood
    [ -x "$blood" ] || die "blood was not found, see README.md"
    if [ -z "${BLOOD_CC:-}" ] && [ -x "$HOME/.local/bin/wgpu-clang" ]; then
        export BLOOD_CC=$HOME/.local/bin/wgpu-clang
    fi
    echo "building..."
    # Blood builds in release mode unless told otherwise.
    (cd -- "$repo" && "$blood" build -o "$stage/pulse") || die "the build failed"
fi
chmod 755 "$stage/pulse"

# % starts a field code in Exec, so a literal one is doubled.
cat >"$stage/pulse.desktop" <<E
[Desktop Entry]
Type=Application
Name=Pulse
GenericName=Terminal
GenericName[tr]=Uçbirim
Comment=A terminal with a heartbeat
Comment[tr]=Nabzı olan bir uçbirim
Exec="${bin//%/%%}"
TryExec=$bin
Icon=pulse
Terminal=false
Categories=System;TerminalEmulator;
Keywords=shell;terminal;console;uçbirim;kabuk;
StartupNotify=true
StartupWMClass=pulse
E
cp -- "$repo/assets/pulse.svg" "$stage/pulse.svg"

# Who else has F12, if anybody: a line of KDE's shortcut file, or a desktop file asking for it.
f12_holder() {
    local rc=$config/kglobalshortcutsrc f
    # "action=keys,default,name" under [component], "action=keys" under [services][file.desktop].
    # Several keys are joined by a literal \t.
    if [ -f "$rc" ]; then
        awk '
            /^\[/ { group = $0; next }
            group == "[services][pulse-toggle.desktop]" || /^_k_/ { next }
            {
                eq = index($0, "=")
                if (!eq) next
                keys = substr($0, eq + 1)
                if (group !~ /^\[services\]/) sub(/,.*/, "", keys)
                n = split(keys, k, /\\t/)
                for (i = 1; i <= n; i++) if (k[i] == "F12") { gsub(/^\[services\]|^\[|\]$/, "", group); sub(/^\[/, "", group); print group; exit }
            }
        ' "$rc" | grep . && return
    fi
    # A key a desktop file asks for is not written down until somebody changes it.
    for f in "$data"/applications/*.desktop "$data"/kglobalaccel/*.desktop /usr/share/applications/*.desktop /usr/share/kglobalaccel/*.desktop; do
        [ -f "$f" ] && [ "${f##*/}" != pulse-toggle.desktop ] || continue
        # Moved to another key since, it does not hold F12.
        if [ -f "$rc" ] && grep -qxF -- "[services][${f##*/}]" "$rc"; then continue; fi
        if grep -qE '^X-KDE-Shortcuts=(.*,)?F12(,|$)' "$f"; then echo "${f##*/}"; return; fi
    done
    return 1
}

taken=$(f12_holder || true)
cat >"$stage/pulse-toggle.desktop" <<E
[Desktop Entry]
Type=Application
Name=Pulse drop-down
Name[tr]=Pulse açılır uçbirim
Comment=Show or hide the drop-down terminal
Comment[tr]=Açılır uçbirimi göster ya da gizle
Exec="${bin//%/%%}" toggle
TryExec=$bin
Icon=pulse
Terminal=false
NoDisplay=true
StartupNotify=false
E
[ "$taken" ] || echo "X-KDE-Shortcuts=F12" >>"$stage/pulse-toggle.desktop"

cat >"$stage/pulse-drop-down.desktop" <<E
[Desktop Entry]
Type=Application
Name=Pulse drop-down
Name[tr]=Pulse açılır uçbirim
Comment=Waits hidden for its key
Comment[tr]=Tuşuna basılana dek gizli bekler
Exec="${bin//%/%%}" --drop-down --hidden
TryExec=$bin
Icon=pulse
Terminal=false
NoDisplay=true
E

# Look at every place before touching any of them.
new=("$stage/pulse" "$stage/pulse.desktop" "$stage/pulse.svg" "$stage/pulse-toggle.desktop")
old=("$bin" "$entry" "$icon" "$toggle")
if [ "$autostart" = yes ]; then
    new+=("$stage/pulse-drop-down.desktop")
    old+=("$login")
fi
for i in "${!old[@]}"; do
    f=${old[$i]}
    [ -e "$f" ] || [ -L "$f" ] || continue
    ours "$f" && continue
    [ -f "$f" ] && [ ! -L "$f" ] && cmp -s -- "$f" "${new[$i]}" && continue
    die "$f already exists and was not installed by this script (or was changed since). Nothing was touched. Move it away and run again."
done

mkdir -p -- "$data/pulse-terminal"
for f in "${old[@]}"; do mkdir -p -- "${f%/*}"; done

# An earlier install may have set up the login start that is now declined.
if [ "$autostart" = no ] && ours "$login"; then
    rm -f -- "$login"
    echo "removed $login"
fi

# The record names the old and the new files until all are in place, so a
# run that is cut short can simply be repeated.
{
    cat -- "$record" 2>/dev/null || true
    for i in "${!old[@]}"; do echo "$(sum_of "${new[$i]}")  ${old[$i]}"; done
} >"$stage/record"
cp -- "$stage/record" "$record.new"
mv -f -- "$record.new" "$record"

# Written beside the target and renamed over it: a running Pulse keeps its old
# file, and nobody ever sees half a file.
for i in "${!old[@]}"; do
    f=${old[$i]}
    tmp=${f%/*}/.${f##*/}.new
    cp -- "${new[$i]}" "$tmp"
    mv -f -- "$tmp" "$f"
    echo "installed $f"
done

for i in "${!old[@]}"; do echo "$(sum_of "${old[$i]}")  ${old[$i]}"; done >"$record.new"
mv -f -- "$record.new" "$record"
refresh_menu

if [ "$taken" ]; then
    echo "note: F12 already belongs to $taken, so Pulse did not take it. In System Settings, under"
    echo "      Keyboard, Shortcuts: free F12 there and run this again, or add the command"
    echo "      \"$bin toggle\" with a key of your choice."
fi

case :$PATH: in
    *:"${bin%/*}":*) ;;
    *) echo "note: ${bin%/*} is not in PATH, so typing 'pulse' will not work until you add it. The menu entry works." ;;
esac
