#!/usr/bin/env bash
# Installs Pulse for the current user. No root.
#
# On macOS, two optional environment variables exist for testing:
#   PULSE_RELEASE_API  GitHub Releases API URL (defaults to dethrandir/pulse)
#   PULSE_APPS_DIR     Directory checked before ~/Applications (defaults to /Applications)
set -euo pipefail

die() { echo "install.sh: $*" >&2; exit 1; }

mac_usage() {
    cat <<'E'
usage: install.sh [--archive FILE] | --uninstall

  (no option)     download the latest macOS package and install it
  --archive FILE  install a local pulse-macos-arm64.tar.gz package
  --uninstall     remove what this script installed; settings are kept
E
}

linux_usage() {
    cat <<'E'
usage: ./install.sh [--binary FILE] [--no-autostart] | --uninstall

  (no option)     build Pulse and install it
  --binary FILE   install an already built binary instead of building
  --no-autostart  do not start the drop-down hidden at login
  --uninstall     remove what this script installed; settings are kept
E
}

mac_bundle_id() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

mac_check_system() {
    local arch os_ver major
    arch=$(uname -m)
    if [ "$arch" != "arm64" ]; then
        die "Pulse requires Apple Silicon (arm64); Intel Macs are not supported."
    fi
    os_ver=$(sw_vers -productVersion 2>/dev/null || echo "")
    major=${os_ver%%.*}
    if [ -z "$major" ] || ! printf '%s\n' "$major" | grep -Eq '^[0-9]+$' || [ "$major" -lt 15 ]; then
        die "Pulse requires macOS 15 or later (found macOS ${os_ver:-unknown})."
    fi
}

mac_pick_apps_dir() {
    local primary=${PULSE_APPS_DIR:-/Applications}
    if [ -d "$primary" ] && [ -w "$primary" ]; then
        printf '%s\n' "$primary"
        return 0
    fi
    printf '%s\n' "$HOME/Applications"
}

mac_is_pulse_link() {
    local link=$1 target
    if [ -L "$link" ]; then
        target=$(readlink "$link" 2>/dev/null || true)
        case $target in
            */Pulse.app/Contents/MacOS/pulse) return 0 ;;
            *) return 1 ;;
        esac
    fi
    [ -f "$link" ] && grep -qxF '# pulse-macos-launcher' "$link"
}

mac_write_launcher() {
    local bin=$1 exe=$2 dir tmp escaped
    dir=${bin%/*}
    tmp="$dir/.pulse.new.$$"
    escaped=$(printf '%s' "$exe" | sed "s/'/'\\\\''/g")
    rm -f -- "$tmp"
    # Use exec wrapper instead of a symlink so macOS resolves NSBundle.mainBundle to Pulse.app.
    cat >"$tmp" <<E
#!/bin/sh
# pulse-macos-launcher
exec '$escaped' "\$@"
E
    chmod 755 "$tmp"
    mv -f -- "$tmp" "$bin"
}

mac_stop_helper() {
    local i
    pkill -TERM -f 'PulseDrop\.app/Contents/MacOS/pulse' 2>/dev/null || return 0
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
        pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' >/dev/null 2>&1 || return 0
        sleep 0.25
    done
    pkill -KILL -f 'PulseDrop\.app/Contents/MacOS/pulse' 2>/dev/null || true
}

mac_remove_dir_if_owned() {
    local dir=$1 uid owner
    [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
    uid=$(id -u)
    owner=$(stat -f '%u' "$dir" 2>/dev/null || echo "")
    if [ "$owner" = "$uid" ]; then
        rm -rf -- "$dir"
        echo "removed $dir"
        return 0
    fi
    return 1
}

mac_parse_release() {
    osascript -l JavaScript -e '
ObjC.import("Foundation");
var data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
var text = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js;
var releases = JSON.parse(text);
if (!Array.isArray(releases)) { releases = [releases]; }
var out = "";
for (var i = 0; i < releases.length; i++) {
    var rel = releases[i];
    if (!rel || rel.draft === true || !Array.isArray(rel.assets)) { continue; }
    var tar = "", sha = "";
    for (var j = 0; j < rel.assets.length; j++) {
        var a = rel.assets[j];
        if (!a || !a.browser_download_url) { continue; }
        if (a.name === "pulse-macos-arm64.tar.gz") { tar = a.browser_download_url; }
        if (a.name === "pulse-macos-arm64.tar.gz.sha256") { sha = a.browser_download_url; }
    }
    if (tar && sha) {
        out = (rel.tag_name || "") + "\t" + tar + "\t" + sha;
        break;
    }
}
out;
'
}

mac_verify_sha256() {
    local file=$1 sumfile=$2 expected actual
    expected=$(tr -d '\r' <"$sumfile" | awk '
        $2 == "pulse-macos-arm64.tar.gz" || $2 == "*pulse-macos-arm64.tar.gz" { print $1; exit }
        NF == 1 { print $1; exit }
    ' | tr 'A-F' 'a-f')
    if [ -z "$expected" ] || ! printf '%s\n' "$expected" | grep -Eq '^[0-9a-f]{64}$'; then
        die "could not read a valid sha256 checksum from $sumfile"
    fi
    actual=$(shasum -a 256 "$file" | awk '{print $1}' | tr 'A-F' 'a-f')
    if [ "$actual" != "$expected" ]; then
        die "sha256 mismatch for pulse-macos-arm64.tar.gz (expected $expected, got $actual). Nothing was touched."
    fi
}

mac_uninstall() {
    local primary=${PULSE_APPS_DIR:-/Applications}
    local bin=$HOME/.local/bin/pulse
    local config=${XDG_CONFIG_HOME:-$HOME/.config}
    case $config in
        /*) ;;
        *) config=$HOME/.config ;;
    esac
    local cache_root=${XDG_CACHE_HOME:-$HOME/.cache}
    case $cache_root in
        /*) ;;
        *) cache_root=$HOME/.cache ;;
    esac

    local removed_any=0
    local found_apps=()
    local candidate id
    for candidate in "$primary/Pulse.app" "$HOME/Applications/Pulse.app"; do
        if [ "$candidate" = "$primary/Pulse.app" ] && [ "$primary" = "$HOME/Applications" ]; then
            continue
        fi
        if [ -e "$candidate" ] || [ -L "$candidate" ]; then
            if [ ! -L "$candidate" ] && [ -d "$candidate" ]; then
                id=$(mac_bundle_id "$candidate")
                if [ "$id" = "io.github.dethrandir.pulse" ]; then
                    found_apps+=("$candidate")
                else
                    echo "kept $candidate: it is not Pulse (bundle identifier: ${id:-none})"
                fi
            else
                echo "kept $candidate: it is not the app bundle this script installed"
            fi
        fi
    done

    if [ "${#found_apps[@]}" -gt 0 ]; then
        for candidate in "${found_apps[@]}"; do
            if [ -x "$candidate/Contents/MacOS/pulse" ]; then
                "$candidate/Contents/MacOS/pulse" --autostart off >/dev/null 2>&1 ||
                    echo "note: could not turn off login start via $candidate; check System Settings > General > Login Items"
            fi
        done
    fi

    if [ "${#found_apps[@]}" -gt 0 ] || pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' >/dev/null 2>&1; then
        mac_stop_helper
    fi

    if [ "${#found_apps[@]}" -gt 0 ]; then
        for candidate in "${found_apps[@]}"; do
            rm -rf -- "$candidate"
            echo "removed $candidate"
            removed_any=1
        done
    fi

    if [ -e "$bin" ] || [ -L "$bin" ]; then
        if mac_is_pulse_link "$bin"; then
            rm -f -- "$bin"
            echo "removed $bin"
            removed_any=1
        else
            echo "kept $bin: it is not the link this script installed"
        fi
    fi

    local cdir tmp_root uid
    uid=$(id -u)
    tmp_root=${TMPDIR:-/tmp}
    tmp_root=${tmp_root%/}
    for cdir in \
        "$cache_root/pulse" \
        "$HOME/Library/Caches/io.github.dethrandir.pulse" \
        "$HOME/Library/Caches/io.github.dethrandir.pulse.drop" \
        "$HOME/Library/Saved Application State/io.github.dethrandir.pulse.savedState" \
        "$tmp_root/pulse-$uid" \
        "/tmp/pulse-$uid"; do
        if mac_remove_dir_if_owned "$cdir"; then
            removed_any=1
        fi
    done

    if [ "$removed_any" -eq 0 ]; then
        echo "Pulse is not installed."
        return 0
    fi
    echo "Your settings in $config/pulse-terminal are kept."
}

mac_main() {
    local mode=install archive=
    while [ $# -gt 0 ]; do
        case $1 in
            --uninstall) mode=uninstall ;;
            --archive)
                [ $# -ge 2 ] || die "--archive needs a file"
                archive=$2
                shift
                ;;
            -h | --help) mac_usage; exit 0 ;;
            *) mac_usage >&2; exit 2 ;;
        esac
        shift
    done

    [ "${HOME:-}" ] || die "HOME is not set"

    if [ "$mode" = uninstall ]; then
        mac_uninstall
        return 0
    fi

    mac_check_system

    local apps dest bin_dir bin existing_id
    apps=$(mac_pick_apps_dir)
    dest="$apps/Pulse.app"
    bin_dir="$HOME/.local/bin"
    bin="$bin_dir/pulse"

    if [ -e "$dest" ] || [ -L "$dest" ]; then
        if [ -L "$dest" ] || [ ! -d "$dest" ]; then
            die "$dest already exists and is not Pulse. Nothing was touched."
        fi
        existing_id=$(mac_bundle_id "$dest")
        if [ "$existing_id" != "io.github.dethrandir.pulse" ]; then
            die "$dest already exists and is not Pulse (bundle identifier: ${existing_id:-none}). Nothing was touched."
        fi
    fi

    if [ -e "$bin" ] || [ -L "$bin" ]; then
        if ! mac_is_pulse_link "$bin"; then
            die "$bin already exists and was not installed by this script. Nothing was touched."
        fi
    fi

    mac_work=$(mktemp -d "${TMPDIR:-/tmp}/pulse-install.XXXXXX")
    mac_stage=
    mac_backup=
    cleanup_mac() {
        if [ -n "${mac_work:-}" ]; then
            rm -rf -- "$mac_work"
        fi
        if [ -n "${mac_stage:-}" ] && [ -d "$mac_stage" ]; then
            rm -rf -- "$mac_stage"
        fi
    }
    trap cleanup_mac EXIT

    local tarball sumfile
    if [ -n "$archive" ]; then
        [ -f "$archive" ] && [ -r "$archive" ] || die "$archive is not a readable file"
        tarball=$archive
    else
        local api=${PULSE_RELEASE_API:-https://api.github.com/repos/dethrandir/pulse/releases?per_page=10}
        local proto_args=(--proto '=https' --proto-redir '=https' --tlsv1.2)
        case $api in
            http://127.0.0.1:* | http://localhost:*) proto_args=() ;;
        esac
        local json parsed tag tar_url sha_url
        json="$mac_work/releases.json"
        if ! curl -fsSL ${proto_args[@]+"${proto_args[@]}"} -H "Accept: application/vnd.github+json" "$api" -o "$json"; then
            die "could not fetch release information from $api"
        fi
        parsed=$(mac_parse_release <"$json" || true)
        if [ -z "$parsed" ]; then
            die "no macOS release package (pulse-macos-arm64.tar.gz) was found yet"
        fi
        IFS=$(printf '\t') read -r tag tar_url sha_url <<EOF
$parsed
EOF
        [ -n "$tar_url" ] && [ -n "$sha_url" ] || die "release metadata is missing download URLs"
        tarball="$mac_work/pulse-macos-arm64.tar.gz"
        sumfile="$mac_work/pulse-macos-arm64.tar.gz.sha256"
        echo "downloading Pulse ${tag:-latest}..."
        curl -fsSL ${proto_args[@]+"${proto_args[@]}"} "$tar_url" -o "$tarball" || die "download failed"
        curl -fsSL ${proto_args[@]+"${proto_args[@]}"} "$sha_url" -o "$sumfile" || die "checksum download failed"
        mac_verify_sha256 "$tarball" "$sumfile"
    fi

    mkdir -p -- "$apps" "$bin_dir"
    mac_stage=$(mktemp -d "$apps/.pulse-install.XXXXXX")
    tar -xzf "$tarball" -C "$mac_stage" || die "could not extract $tarball"

    local new_app="$mac_stage/Pulse.app"
    [ -d "$new_app" ] || die "archive does not contain Pulse.app"
    local new_id
    new_id=$(mac_bundle_id "$new_app")
    [ "$new_id" = "io.github.dethrandir.pulse" ] || die "archive Pulse.app has unexpected bundle identifier: ${new_id:-none}"
    codesign --verify --deep --strict "$new_app" || die "signature verification failed"

    local upgrading=0
    if [ -d "$dest" ]; then
        upgrading=1
        mac_backup="$apps/.Pulse.app.old.$$"
        rm -rf -- "$mac_backup"
        mv -- "$dest" "$mac_backup"
        if ! mv -- "$new_app" "$dest"; then
            mv -- "$mac_backup" "$dest" || true
            die "could not replace $dest"
        fi
        rm -rf -- "$mac_backup"
    else
        mv -- "$new_app" "$dest"
    fi
    rm -rf -- "$mac_stage"
    mac_stage=

    mac_write_launcher "$bin" "$dest/Contents/MacOS/pulse"

    # End any running drop-down helper so the next toggle uses the new version.
    # Open normal Pulse windows keep running untouched.
    if [ "$upgrading" -eq 1 ]; then
        mac_stop_helper
    fi

    echo "installed $dest"
    echo "installed $bin"

    if [ "$upgrading" -eq 1 ]; then
        echo "note: open Pulse windows keep the old version until you close them."
    fi

    case :$PATH: in
        *:"$bin_dir":*) ;;
        *)
            echo "note: $bin_dir is not in PATH, so add this line to your shell profile (~/.zshrc):"
            echo "      export PATH=\"\$HOME/.local/bin:\$PATH\""
            ;;
    esac
}

linux_main() {
    local mode=install
    local binary=
    local autostart=yes
    while [ $# -gt 0 ]; do
        case $1 in
            --uninstall) mode=uninstall ;;
            --no-autostart) autostart=no ;;
            --binary) [ $# -ge 2 ] || die "--binary needs a file"; binary=$2; shift ;;
            -h | --help) linux_usage; exit 0 ;;
            *) linux_usage >&2; exit 2 ;;
        esac
        shift
    done

    [ "${HOME:-}" ] || die "HOME is not set"
    local src=${BASH_SOURCE[0]:-}
    local repo=
    if [ -n "$src" ]; then
        repo=$(cd -- "$(dirname -- "$src")" && pwd)
    fi
    if [ "$mode" = install ] && [ -z "$binary" ] && { [ -z "$repo" ] || [ ! -f "$repo/package.blood" ] || [ ! -f "$repo/assets/pulse.svg" ]; }; then
        die "there is no Linux package yet; clone https://github.com/dethrandir/pulse and run ./install.sh"
    fi
    # The XDG spec ignores a relative XDG_DATA_HOME.
    local data config
    case ${XDG_DATA_HOME:-} in
        /*) data=$XDG_DATA_HOME ;;
        *) data=$HOME/.local/share ;;
    esac
    case ${XDG_CONFIG_HOME:-} in
        /*) config=$XDG_CONFIG_HOME ;;
        *) config=$HOME/.config ;;
    esac
    local bin=$HOME/.local/bin/pulse
    local entry=$data/applications/pulse.desktop
    local icon=$data/icons/hicolor/scalable/apps/pulse.svg
    # The drop-down: what a key is bound to, and its hidden start at login.
    local toggle=$data/applications/pulse-toggle.desktop
    local login=$config/autostart/pulse-drop-down.desktop
    # What we installed, as "sha256  path" lines, so nothing else is ever replaced or removed.
    local record=$data/pulse-terminal/installed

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
}

main() {
    case $(uname -s) in
        Darwin) mac_main "$@" ;;
        *) linux_main "$@" ;;
    esac
}

main "$@"
