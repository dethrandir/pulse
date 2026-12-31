#!/usr/bin/env bash
# Builds Pulse and installs it for the current user. No root.
set -euo pipefail

usage() {
    cat <<'E'
usage: ./install.sh [--binary FILE] | --uninstall

  (no option)    build Pulse and install it
  --binary FILE  install an already built binary instead of building
  --uninstall    remove what this script installed; settings are kept
E
}

die() { echo "install.sh: $*" >&2; exit 1; }

mode=install
binary=
while [ $# -gt 0 ]; do
    case $1 in
        --uninstall) mode=uninstall ;;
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
bin=$HOME/.local/bin/pulse
entry=$data/applications/pulse.desktop
icon=$data/icons/hicolor/scalable/apps/pulse.svg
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
    for f in "$bin" "$entry" "$icon"; do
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
    echo "Your settings in ${XDG_CONFIG_HOME:-$HOME/.config}/pulse-terminal are kept."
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

# Look at all three places before touching any of them.
new=("$stage/pulse" "$stage/pulse.desktop" "$stage/pulse.svg")
old=("$bin" "$entry" "$icon")
for i in 0 1 2; do
    f=${old[$i]}
    [ -e "$f" ] || [ -L "$f" ] || continue
    ours "$f" && continue
    [ -f "$f" ] && [ ! -L "$f" ] && cmp -s -- "$f" "${new[$i]}" && continue
    die "$f already exists and was not installed by this script (or was changed since). Nothing was touched. Move it away and run again."
done

mkdir -p -- "$data/pulse-terminal" "${bin%/*}" "${entry%/*}" "${icon%/*}"

# The record names the old and the new files until all are in place, so a
# run that is cut short can simply be repeated.
{
    cat -- "$record" 2>/dev/null || true
    for i in 0 1 2; do echo "$(sum_of "${new[$i]}")  ${old[$i]}"; done
} >"$stage/record"
cp -- "$stage/record" "$record.new"
mv -f -- "$record.new" "$record"

# Written beside the target and renamed over it: a running Pulse keeps its old
# file, and nobody ever sees half a file.
for i in 0 1 2; do
    f=${old[$i]}
    tmp=${f%/*}/.${f##*/}.new
    cp -- "${new[$i]}" "$tmp"
    mv -f -- "$tmp" "$f"
    echo "installed $f"
done

for i in 0 1 2; do echo "$(sum_of "${old[$i]}")  ${old[$i]}"; done >"$record.new"
mv -f -- "$record.new" "$record"
refresh_menu

case :$PATH: in
    *:"${bin%/*}":*) ;;
    *) echo "note: ${bin%/*} is not in PATH, so typing 'pulse' will not work until you add it. The menu entry works." ;;
esac
