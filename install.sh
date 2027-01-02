#!/bin/sh
# Installs Pulse for the current user. No root.
#
# Optional environment variables for testing:
#   PULSE_RELEASE_API  GitHub Releases API URL (defaults to dethrandir/pulse)
#   PULSE_APPS_DIR     macOS directory checked before ~/Applications (defaults to /Applications)
set -eu

die() {
    printf 'install.sh: %s\n' "$*" >&2
    exit 1
}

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
usage: install.sh [--archive FILE | --binary FILE] [--no-autostart] | --uninstall

  (no option)     download the latest Linux package (or build when run from a clone)
  --archive FILE  install a local pulse-linux-<arch>.tar.gz package
  --binary FILE   install an already built binary instead of building (from a clone)
  --no-autostart  do not start the drop-down hidden at login
  --uninstall     remove what this script installed; settings are kept
E
}

is_https_or_local_url() {
    case $1 in
        https://*) return 0 ;;
        http://127.0.0.1:* | http://localhost:*)
            [ "${2:-0}" = "1" ] && return 0
            return 1
            ;;
        *) return 1 ;;
    esac
}

# Fetch URL to output file using curl (or wget if curl is absent).
# Enforces HTTPS-only for both the URL and redirects, except localhost test servers.
fetch_url() {
    url=$1
    out=$2
    accept=${3:-}
    allow_local=${4:-0}

    is_https_or_local_url "$url" "$allow_local" ||
        die "refusing non-HTTPS URL: $url"

    if command -v curl >/dev/null 2>&1; then
        if [ "$allow_local" = "1" ]; then
            if [ -n "$accept" ]; then
                curl -fsSL -H "Accept: $accept" "$url" -o "$out"
            else
                curl -fsSL "$url" -o "$out"
            fi
        else
            if [ -n "$accept" ]; then
                curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 -H "Accept: $accept" "$url" -o "$out"
            else
                curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 "$url" -o "$out"
            fi
        fi
        return $?
    fi

    if command -v wget >/dev/null 2>&1; then
        if wget --version 2>/dev/null | grep -q 'Wget2'; then
            if [ "$allow_local" = "1" ]; then
                if [ -n "$accept" ]; then
                    wget --no-hsts --max-redirect=5 -q --header="Accept: $accept" -O "$out" "$url"
                else
                    wget --no-hsts --max-redirect=5 -q -O "$out" "$url"
                fi
            else
                if [ -n "$accept" ]; then
                    wget --no-hsts --https-only --max-redirect=5 -q --header="Accept: $accept" -O "$out" "$url"
                else
                    wget --no-hsts --https-only --max-redirect=5 -q -O "$out" "$url"
                fi
            fi
            return $?
        fi

        # GNU Wget 1.x only applies --https-only in recursive mode, so follow redirects manually.
        cur=$url
        hops=0
        hdr="${out}.hdr.$$"
        while [ "$hops" -lt 6 ]; do
            is_https_or_local_url "$cur" "$allow_local" || {
                rm -f -- "$hdr"
                die "refusing non-HTTPS redirect: $cur"
            }
            if [ "$allow_local" = "1" ]; then
                if [ -n "$accept" ]; then
                    wget --no-hsts --max-redirect=0 -S --header="Accept: $accept" -O "$out" "$cur" 2>"$hdr"
                else
                    wget --no-hsts --max-redirect=0 -S -O "$out" "$cur" 2>"$hdr"
                fi
            else
                if [ -n "$accept" ]; then
                    wget --no-hsts --secure-protocol=TLSv1_2 --max-redirect=0 -S --header="Accept: $accept" -O "$out" "$cur" 2>"$hdr"
                else
                    wget --no-hsts --secure-protocol=TLSv1_2 --max-redirect=0 -S -O "$out" "$cur" 2>"$hdr"
                fi
            fi && {
                rm -f -- "$hdr"
                return 0
            }
            next=$(tr -d '\r' <"$hdr" | sed -n 's/^[[:space:]]*[Ll]ocation:[[:space:]]*//p' | head -n 1)
            rm -f -- "$hdr"
            [ -n "$next" ] || return 1
            cur=$next
            hops=$((hops + 1))
        done
        return 1
    fi

    die "neither curl nor wget was found; install curl and run again"
}

# Parse GitHub Releases JSON (array or single object) without jq or python.
# Emits: "<tag>\t<tar_url>\t<sha_url>" for the first non-draft release containing both assets.
parse_release_json() {
    tar_name=$1
    sha_name=$2
    awk -v tar_name="$tar_name" -v sha_name="$sha_name" '
    function unescape(s,    out, i, c, n) {
        out = ""
        n = length(s)
        for (i = 1; i <= n; i++) {
            c = substr(s, i, 1)
            if (c == "\\" && i < n) {
                i++
                c = substr(s, i, 1)
                if (c == "n") out = out "\n"
                else if (c == "r") out = out "\r"
                else if (c == "t") out = out "\t"
                else out = out c
            } else {
                out = out c
            }
        }
        return out
    }
    function emit_token(type, val) {
        if (done) return
        if (type == "{") {
            depth++
            expect_key[depth] = 1
            key[depth] = ""
            if (root == "") root = "obj"
            if (rel_depth == 0 && ((root == "arr" && depth == 1) || (root == "obj" && depth == 1))) {
                rel_depth = depth
                tag = ""; draft = 0; tar_url = ""; sha_url = ""; in_assets = 0; assets_arr_depth = 0
            } else if (in_assets && depth == assets_arr_depth + 1) {
                asset_name = ""; asset_url = ""
            }
            return
        }
        if (type == "}") {
            if (in_assets && depth == assets_arr_depth + 1) {
                if (asset_name == tar_name && asset_url != "") tar_url = asset_url
                if (asset_name == sha_name && asset_url != "") sha_url = asset_url
            }
            if (rel_depth > 0 && depth == rel_depth) {
                if (!draft && tar_url != "" && sha_url != "") {
                    printf "%s\t%s\t%s\n", tag, tar_url, sha_url
                    done = 1
                }
                rel_depth = 0
                in_assets = 0
            }
            expect_key[depth] = 0
            key[depth] = ""
            depth--
            return
        }
        if (type == "[") {
            if (root == "") root = "arr"
            if (rel_depth > 0 && depth == rel_depth && key[depth] == "assets") {
                in_assets = 1
                assets_arr_depth = arr_depth
            }
            arr_depth++
            return
        }
        if (type == "]") {
            arr_depth--
            if (in_assets && arr_depth == assets_arr_depth) {
                in_assets = 0
            }
            return
        }
        if (type == ":") {
            expect_key[depth] = 0
            return
        }
        if (type == ",") {
            expect_key[depth] = 1
            key[depth] = ""
            return
        }
        if (expect_key[depth]) {
            if (type == "str") key[depth] = val
            return
        }
        k = key[depth]
        if (rel_depth > 0 && depth == rel_depth) {
            if (k == "tag_name" && type == "str") tag = val
            else if (k == "draft" && type == "lit") draft = (val == "true")
        } else if (in_assets && depth == assets_arr_depth + 1) {
            if (k == "name" && type == "str") asset_name = val
            else if (k == "browser_download_url" && type == "str") asset_url = val
        }
    }
    BEGIN {
        depth = 0; arr_depth = 0; rel_depth = 0; in_assets = 0; assets_arr_depth = 0
        root = ""; done = 0; buf = ""
    }
    {
        if (buf != "") buf = buf "\n" $0
        else buf = $0
    }
    END {
        len = length(buf)
        i = 1
        while (i <= len && !done) {
            c = substr(buf, i, 1)
            if (c == " " || c == "\t" || c == "\n" || c == "\r") {
                i++
                continue
            }
            if (c == "{" || c == "}" || c == "[" || c == "]" || c == ":" || c == ",") {
                emit_token(c, c)
                i++
                continue
            }
            if (c == "\"") {
                j = i + 1
                raw = ""
                while (j <= len) {
                    ch = substr(buf, j, 1)
                    if (ch == "\\" && j < len) {
                        raw = raw ch substr(buf, j + 1, 1)
                        j += 2
                        continue
                    }
                    if (ch == "\"") {
                        j++
                        break
                    }
                    raw = raw ch
                    j++
                }
                emit_token("str", unescape(raw))
                i = j
                continue
            }
            j = i
            lit = ""
            while (j <= len) {
                ch = substr(buf, j, 1)
                if (ch == " " || ch == "\t" || ch == "\n" || ch == "\r" || ch == "," || ch == "}" || ch == "]") break
                lit = lit ch
                j++
            }
            emit_token("lit", lit)
            i = j
        }
    }
    '
}

verify_sha256() {
    file=$1
    sumfile=$2
    asset_name=$3
    expected=$(tr -d '\r' <"$sumfile" | awk -v name="$asset_name" '
        $2 == name || $2 == "*" name { print $1; exit }
        NF == 1 { print $1; exit }
    ' | tr 'A-F' 'a-f')
    if [ -z "$expected" ] || ! printf '%s\n' "$expected" | grep -Eq '^[0-9a-f]{64}$'; then
        die "could not read a valid sha256 checksum from $sumfile"
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum -- "$file" | awk '{print $1}' | tr 'A-F' 'a-f')
    else
        actual=$(shasum -a 256 "$file" | awk '{print $1}' | tr 'A-F' 'a-f')
    fi
    if [ "$actual" != "$expected" ]; then
        die "sha256 mismatch for $asset_name (expected $expected, got $actual). Nothing was touched."
    fi
}

mac_bundle_id() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

mac_check_system() {
    arch=$(uname -m)
    if [ "$arch" != "arm64" ]; then
        die "Pulse requires Apple Silicon (arm64); Intel Macs are not supported."
    fi
    os_ver=$(sw_vers -productVersion 2>/dev/null || printf '')
    major=${os_ver%%.*}
    if [ -z "$major" ] || ! printf '%s\n' "$major" | grep -Eq '^[0-9]+$' || [ "$major" -lt 15 ]; then
        die "Pulse requires macOS 15 or later (found macOS ${os_ver:-unknown})."
    fi
}

mac_pick_apps_dir() {
    primary=${PULSE_APPS_DIR:-/Applications}
    if [ -d "$primary" ] && [ -w "$primary" ]; then
        printf '%s\n' "$primary"
        return 0
    fi
    printf '%s\n' "$HOME/Applications"
}

mac_is_pulse_link() {
    link=$1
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
    bin=$1
    exe=$2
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
    pkill -TERM -f 'PulseDrop\.app/Contents/MacOS/pulse' 2>/dev/null || return 0
    for _i in 1 2 3 4 5 6 7 8 9 10 11 12; do
        pgrep -f 'PulseDrop\.app/Contents/MacOS/pulse' >/dev/null 2>&1 || return 0
        sleep 0.25
    done
    pkill -KILL -f 'PulseDrop\.app/Contents/MacOS/pulse' 2>/dev/null || true
}

mac_remove_dir_if_owned() {
    dir=$1
    [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
    uid=$(id -u)
    owner=$(stat -f '%u' "$dir" 2>/dev/null || printf '')
    if [ "$owner" = "$uid" ]; then
        rm -rf -- "$dir"
        printf 'removed %s\n' "$dir"
        return 0
    fi
    return 1
}

mac_parse_release() {
    parse_release_json "pulse-macos-arm64.tar.gz" "pulse-macos-arm64.tar.gz.sha256"
}

mac_uninstall() {
    primary=${PULSE_APPS_DIR:-/Applications}
    bin=$HOME/.local/bin/pulse
    config=${XDG_CONFIG_HOME:-$HOME/.config}
    case $config in
        /*) ;;
        *) config=$HOME/.config ;;
    esac
    cache_root=${XDG_CACHE_HOME:-$HOME/.cache}
    case $cache_root in
        /*) ;;
        *) cache_root=$HOME/.cache ;;
    esac

    removed_any=0
    found_apps=""
    for candidate in "$primary/Pulse.app" "$HOME/Applications/Pulse.app"; do
        if [ "$candidate" = "$primary/Pulse.app" ] && [ "$primary" = "$HOME/Applications" ]; then
            continue
        fi
        if [ -e "$candidate" ] || [ -L "$candidate" ]; then
            if [ ! -L "$candidate" ] && [ -d "$candidate" ]; then
                id=$(mac_bundle_id "$candidate")
                if [ "$id" = "io.github.dethrandir.pulse" ]; then
                    if [ -x "$candidate/Contents/MacOS/pulse" ]; then
                        "$candidate/Contents/MacOS/pulse" --autostart off >/dev/null 2>&1 ||
                            printf 'note: could not turn off login start via %s; check System Settings > General > Login Items\n' "$candidate"
                    fi
                    if [ -n "$found_apps" ]; then
                        found_apps="${found_apps}
${candidate}"
                    else
                        found_apps=$candidate
                    fi
                else
                    printf 'kept %s: it is not Pulse (bundle identifier: %s)\n' "$candidate" "${id:-none}"
                fi
            else
                printf 'kept %s: it is not the app bundle this script installed\n' "$candidate"
            fi
        fi
    done

    if [ -n "$found_apps" ]; then
        old_ifs=$IFS
        IFS='
'
        for candidate in $found_apps; do
            IFS=$old_ifs
            [ -n "$candidate" ] || continue
            rm -rf -- "$candidate"
            printf 'removed %s\n' "$candidate"
            removed_any=1
            IFS='
'
        done
        IFS=$old_ifs
    fi

    if [ -e "$bin" ] || [ -L "$bin" ]; then
        if mac_is_pulse_link "$bin"; then
            rm -f -- "$bin"
            printf 'removed %s\n' "$bin"
            removed_any=1
        else
            printf 'kept %s: it is not the link this script installed\n' "$bin"
        fi
    fi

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
        printf 'Pulse is not installed.\n'
    else
        printf 'Your settings in %s/pulse-terminal are kept.\n' "$config"
    fi
    # Last, because this script may be running in the drop-down and ends with it.
    trap '' HUP
    mac_stop_helper
}

mac_main() {
    mode=install
    archive=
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
    mac_dest=$dest
    cleanup_mac() {
        if [ -n "${mac_work:-}" ]; then
            rm -rf -- "$mac_work"
        fi
        if [ -n "${mac_stage:-}" ] && [ -d "$mac_stage" ]; then
            rm -rf -- "$mac_stage"
        fi
        # Cut short between the two renames: the old version goes back.
        if [ -n "${mac_backup:-}" ] && [ -d "$mac_backup" ] && [ ! -e "$mac_dest" ]; then
            mv -- "$mac_backup" "$mac_dest"
        fi
    }
    trap cleanup_mac EXIT

    if [ -n "$archive" ]; then
        [ -f "$archive" ] && [ -r "$archive" ] || die "$archive is not a readable file"
        tarball=$archive
    else
        api=${PULSE_RELEASE_API:-https://api.github.com/repos/dethrandir/pulse/releases?per_page=10}
        allow_local=0
        case $api in
            http://127.0.0.1:* | http://localhost:*) allow_local=1 ;;
        esac
        json="$mac_work/releases.json"
        if ! fetch_url "$api" "$json" "application/vnd.github+json" "$allow_local"; then
            die "could not fetch release information from $api"
        fi
        parsed=$(mac_parse_release <"$json" || true)
        if [ -z "$parsed" ]; then
            die "no macOS release package (pulse-macos-arm64.tar.gz) was found yet"
        fi
        tab=$(printf '\t')
        tag=${parsed%%"$tab"*}
        rest=${parsed#*"$tab"}
        tar_url=${rest%%"$tab"*}
        sha_url=${rest#*"$tab"}
        [ -n "$tar_url" ] && [ -n "$sha_url" ] || die "release metadata is missing download URLs"
        tarball="$mac_work/pulse-macos-arm64.tar.gz"
        sumfile="$mac_work/pulse-macos-arm64.tar.gz.sha256"
        printf 'downloading Pulse %s...\n' "${tag:-latest}"
        fetch_url "$tar_url" "$tarball" "" "$allow_local" || die "download failed"
        fetch_url "$sha_url" "$sumfile" "" "$allow_local" || die "checksum download failed"
        verify_sha256 "$tarball" "$sumfile" "pulse-macos-arm64.tar.gz"
    fi

    mkdir -p -- "$apps" "$bin_dir"
    mac_stage=$(mktemp -d "$apps/.pulse-install.XXXXXX")
    tar -xzf "$tarball" -C "$mac_stage" || die "could not extract $tarball"

    new_app="$mac_stage/Pulse.app"
    [ -d "$new_app" ] || die "archive does not contain Pulse.app"
    new_id=$(mac_bundle_id "$new_app")
    [ "$new_id" = "io.github.dethrandir.pulse" ] || die "archive Pulse.app has unexpected bundle identifier: ${new_id:-none}"
    codesign --verify --deep --strict "$new_app" || die "signature verification failed"

    upgrading=0
    if [ -d "$dest" ]; then
        upgrading=1
        mac_backup="$apps/.Pulse.app.old.$$"
        rm -rf -- "$mac_backup"
        mv -- "$dest" "$mac_backup"
        mv -- "$new_app" "$dest" || die "could not replace $dest"
        rm -rf -- "$mac_backup"
    else
        mv -- "$new_app" "$dest"
    fi
    rm -rf -- "$mac_stage"
    mac_stage=

    mac_write_launcher "$bin" "$dest/Contents/MacOS/pulse"

    printf 'installed %s\n' "$dest"
    printf 'installed %s\n' "$bin"

    if [ "$upgrading" -eq 1 ]; then
        printf 'note: open Pulse windows and the drop-down keep the old version until you close them or log in again.\n'
    fi

    case :$PATH: in
        *:"$bin_dir":*) ;;
        *)
            printf 'note: %s is not in PATH, so add this line to your shell profile (~/.zshrc):\n' "$bin_dir"
            printf '      export PATH="$HOME/.local/bin:$PATH"\n'
            ;;
    esac
}

linux_detect_arch() {
    raw=$(uname -m)
    case $raw in
        x86_64 | amd64) printf 'x86_64\n' ;;
        aarch64 | arm64) printf 'aarch64\n' ;;
        *) die "Pulse does not have a Linux package for CPU architecture '$raw' (supported: x86_64, aarch64)." ;;
    esac
}

linux_detect_glibc() {
    ver=
    if command -v getconf >/dev/null 2>&1; then
        ver=$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}' || true)
    fi
    if [ -z "$ver" ] && command -v ldd >/dev/null 2>&1; then
        ver=$(ldd --version 2>&1 | head -n 1 | grep -oE '[0-9]+\.[0-9]+' | tail -n 1 || true)
    fi
    printf '%s\n' "$ver"
}

version_lt() {
    # Returns 0 if version $1 < version $2 (numeric major.minor[.patch]).
    awk -v a="$1" -v b="$2" '
        BEGIN {
            na = split(a, va, ".")
            nb = split(b, vb, ".")
            n = (na > nb) ? na : nb
            for (i = 1; i <= n; i++) {
                xa = (i <= na) ? va[i] + 0 : 0
                xb = (i <= nb) ? vb[i] + 0 : 0
                if (xa < xb) exit 0
                if (xa > xb) exit 1
            }
            exit 1
        }
    '
}

linux_check_glibc() {
    min=$1
    found=$(linux_detect_glibc)
    if [ -z "$found" ]; then
        return 0
    fi
    if version_lt "$found" "$min"; then
        die "Pulse requires glibc $min or newer (found glibc $found)."
    fi
}

linux_distro_family() {
    id=
    like=
    if [ -r /etc/os-release ]; then
        id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"' | head -n 1)
        like=$(sed -n 's/^ID_LIKE=//p' /etc/os-release | tr -d '"' | head -n 1)
    fi
    for tok in $id $like; do
        case $tok in
            ubuntu | debian | linuxmint | pop | elementary | raspbian | zorin | kali)
                printf 'debian\n'; return 0 ;;
            fedora | rhel | centos | rocky | almalinux | nobara | bazzite)
                printf 'fedora\n'; return 0 ;;
            arch | manjaro | endeavouros | cachyos | garuda | arcolinux)
                printf 'arch\n'; return 0 ;;
            opensuse* | sles | suse)
                printf 'suse\n'; return 0 ;;
        esac
    done
    printf 'unknown\n'
}

linux_pkg_for_lib() {
    fam=$1
    lib=$2
    case "$fam:$lib" in
        debian:libwayland-client.so.0) printf 'libwayland-client0' ;;
        debian:libxkbcommon.so.0)      printf 'libxkbcommon0' ;;
        debian:libcairo.so.2)          printf 'libcairo2' ;;
        debian:libxcb.so.1)            printf 'libxcb1' ;;
        debian:libxcb-randr.so.0)      printf 'libxcb-randr0' ;;
        debian:libharfbuzz.so.0)       printf 'libharfbuzz0b' ;;
        debian:libfontconfig.so.1)     printf 'libfontconfig1' ;;
        debian:libfreetype.so.6)       printf 'libfreetype6' ;;
        debian:libvulkan.so.1)         printf 'libvulkan1' ;;
        debian:libgcc_s.so.1)          printf 'libgcc-s1' ;;
        fedora:libwayland-client.so.0) printf 'libwayland-client' ;;
        fedora:libxkbcommon.so.0)      printf 'libxkbcommon' ;;
        fedora:libcairo.so.2)          printf 'cairo' ;;
        fedora:libxcb.so.1)            printf 'libxcb' ;;
        fedora:libxcb-randr.so.0)      printf 'libxcb' ;;
        fedora:libharfbuzz.so.0)       printf 'harfbuzz' ;;
        fedora:libfontconfig.so.1)     printf 'fontconfig' ;;
        fedora:libfreetype.so.6)       printf 'freetype' ;;
        fedora:libvulkan.so.1)         printf 'vulkan-loader' ;;
        fedora:libgcc_s.so.1)          printf 'libgcc' ;;
        arch:libwayland-client.so.0)   printf 'wayland' ;;
        arch:libxkbcommon.so.0)        printf 'libxkbcommon' ;;
        arch:libcairo.so.2)            printf 'cairo' ;;
        arch:libxcb.so.1)              printf 'libxcb' ;;
        arch:libxcb-randr.so.0)        printf 'libxcb' ;;
        arch:libharfbuzz.so.0)         printf 'harfbuzz' ;;
        arch:libfontconfig.so.1)       printf 'fontconfig' ;;
        arch:libfreetype.so.6)         printf 'freetype2' ;;
        arch:libvulkan.so.1)           printf 'vulkan-icd-loader' ;;
        arch:libgcc_s.so.1)            printf 'gcc-libs' ;;
        suse:libwayland-client.so.0)   printf 'libwayland-client0' ;;
        suse:libxkbcommon.so.0)        printf 'libxkbcommon0' ;;
        suse:libcairo.so.2)            printf 'libcairo2' ;;
        suse:libxcb.so.1)              printf 'libxcb1' ;;
        suse:libxcb-randr.so.0)        printf 'libxcb-randr0' ;;
        suse:libharfbuzz.so.0)         printf 'libharfbuzz0' ;;
        suse:libfontconfig.so.1)       printf 'fontconfig' ;;
        suse:libfreetype.so.6)         printf 'libfreetype6' ;;
        suse:libvulkan.so.1)           printf 'libvulkan1' ;;
        suse:libgcc_s.so.1)            printf 'libgcc_s1' ;;
        *) printf '%s' "$lib" ;;
    esac
}

linux_install_cmd() {
    case $1 in
        debian) printf 'sudo apt install' ;;
        fedora) printf 'sudo dnf install' ;;
        arch)   printf 'sudo pacman -S' ;;
        suse)   printf 'sudo zypper install' ;;
        *)      printf '' ;;
    esac
}

linux_check_libs() {
    bin_path=$1
    command -v ldd >/dev/null 2>&1 || return 0
    ldd_out=$(env -u LD_LIBRARY_PATH ldd -- "$bin_path" 2>&1 || true)
    if printf '%s\n' "$ldd_out" | grep -qE "version 'GLIBC_[0-9]+(\.[0-9]+)+' not found|GLIBC_[0-9]+(\.[0-9]+)+' not found"; then
        req=$(printf '%s\n' "$ldd_out" | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/^GLIBC_//' | sort -Vu | tail -n 1 || true)
        found=$(linux_detect_glibc)
        die "Pulse requires glibc ${req:-newer} (found glibc ${found:-unknown}). Nothing was installed."
    fi
    missing=$(printf '%s\n' "$ldd_out" | awk '/=> not found/ { print $1 }' | sort -u || true)
    if [ -n "$missing" ]; then
        fam=$(linux_distro_family)
        pkgs=
        for lib in $missing; do
            pkg=$(linux_pkg_for_lib "$fam" "$lib")
            case " $pkgs " in
                *" $pkg "*) ;;
                *) pkgs="${pkgs:+$pkgs }$pkg" ;;
            esac
        done
        cmd=$(linux_install_cmd "$fam")
        printf 'install.sh: missing system libraries:\n' >&2
        for lib in $missing; do
            printf '  %s\n' "$lib" >&2
        done
        if [ -n "$cmd" ]; then
            printf 'Install them first, then run this script again:\n  %s %s\n' "$cmd" "$pkgs" >&2
        else
            printf 'Install the packages providing these libraries, then run this script again.\n' >&2
        fi
        printf 'Nothing was installed.\n' >&2
        exit 1
    fi
}

linux_warn_vulkan() {
    if command -v ldconfig >/dev/null 2>&1; then
        if ! ldconfig -p 2>/dev/null | grep -q 'libvulkan\.so\.1'; then
            fam=$(linux_distro_family)
            pkg=$(linux_pkg_for_lib "$fam" "libvulkan.so.1")
            cmd=$(linux_install_cmd "$fam")
            if [ -n "$cmd" ]; then
                printf 'note: libvulkan.so.1 was not found; Pulse needs a Vulkan loader and GPU driver:\n      %s %s\n' "$cmd" "$pkg"
            else
                printf 'note: libvulkan.so.1 was not found; Pulse needs a Vulkan loader and GPU driver to open a window.\n'
            fi
        fi
    fi
}

linux_find_repo() {
    case ${0:-} in
        */*)
            if [ -f "$0" ]; then
                cand=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
                if [ -f "$cand/package.blood" ] && [ -f "$cand/assets/pulse.svg" ] && [ -f "$cand/install.sh" ]; then
                    printf '%s\n' "$cand"
                    return 0
                fi
            fi
            ;;
        install.sh)
            if [ -f "$0" ]; then
                cand=$(pwd)
                if [ -f "$cand/package.blood" ] && [ -f "$cand/assets/pulse.svg" ] && [ -f "$cand/install.sh" ]; then
                    printf '%s\n' "$cand"
                    return 0
                fi
            fi
            ;;
    esac
    return 1
}

linux_sum_of() {
    sha256sum -- "$1" | cut -d' ' -f1
}

linux_ours() {
    f=$1
    rec=$2
    [ -f "$f" ] && [ ! -L "$f" ] && [ -f "$rec" ] &&
        grep -qxF -- "$(linux_sum_of "$f")  $f" "$rec"
}

linux_remove_dir_if_owned() {
    dir=$1
    [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
    uid=$(id -u)
    owner=$(stat -c '%u' "$dir" 2>/dev/null || printf '')
    if [ "$owner" = "$uid" ]; then
        rm -rf -- "$dir"
        return 0
    fi
    return 1
}

linux_main() {
    mode=install
    archive=
    binary=
    autostart=yes
    while [ $# -gt 0 ]; do
        case $1 in
            --uninstall) mode=uninstall ;;
            --no-autostart) autostart=no ;;
            --archive)
                [ $# -ge 2 ] || die "--archive needs a file"
                archive=$2
                shift
                ;;
            --binary)
                [ $# -ge 2 ] || die "--binary needs a file"
                binary=$2
                shift
                ;;
            -h | --help) linux_usage; exit 0 ;;
            *) linux_usage >&2; exit 2 ;;
        esac
        shift
    done

    if [ -n "$archive" ] && [ -n "$binary" ]; then
        die "use either --archive or --binary, not both"
    fi

    [ "${HOME:-}" ] || die "HOME is not set"

    repo=$(linux_find_repo || true)

    # The XDG spec ignores relative XDG_*_HOME values.
    case ${XDG_DATA_HOME:-} in
        /*) data=$XDG_DATA_HOME ;;
        *) data=$HOME/.local/share ;;
    esac
    case ${XDG_CONFIG_HOME:-} in
        /*) config=$XDG_CONFIG_HOME ;;
        *) config=$HOME/.config ;;
    esac
    case ${XDG_CACHE_HOME:-} in
        /*) cache_root=$XDG_CACHE_HOME ;;
        *) cache_root=$HOME/.cache ;;
    esac

    bin=$HOME/.local/bin/pulse
    lib_dir=$HOME/.local/lib/pulse-terminal
    wgpu_lib=$lib_dir/libwgpu_native.so
    entry=$data/applications/pulse.desktop
    icon=$data/icons/hicolor/scalable/apps/pulse.svg
    toggle=$data/applications/pulse-toggle.desktop
    login=$config/autostart/pulse-drop-down.desktop
    pulse_data=$data/pulse-terminal
    lic_dir=$pulse_data/licenses
    record=$pulse_data/installed

    refresh_menu() {
        # Only nudges caches; the desktop also notices the files by itself.
        [ -d "$data/icons/hicolor" ] && touch "$data/icons/hicolor"
        if command -v kbuildsycoca6 >/dev/null 2>&1; then
            kbuildsycoca6 >/dev/null 2>&1 || true
        fi
    }

    if [ "$mode" = uninstall ]; then
        removed_any=0
        if [ -f "$record" ]; then
            # Collect unique recorded paths; avoid {64} for mawk compatibility.
            recorded=$(awk 'length($1) == 64 && $0 ~ /^[0-9a-f]+  / { print substr($0, 67) }' "$record" | sort -u)
            old_ifs=$IFS
            IFS='
'
            for f in $recorded; do
                IFS=$old_ifs
                [ -n "$f" ] || continue
                case $f in
                    "$bin" | "$wgpu_lib" | "$entry" | "$icon" | "$toggle" | "$login" | "$lic_dir"/*)
                        if linux_ours "$f" "$record"; then
                            rm -f -- "$f"
                            printf 'removed %s\n' "$f"
                            removed_any=1
                        elif [ -e "$f" ] || [ -L "$f" ]; then
                            printf 'kept %s: it is not the file this script installed\n' "$f"
                        fi
                        ;;
                esac
                IFS='
'
            done
            IFS=$old_ifs
            rm -f -- "$record"
        else
            for f in "$bin" "$wgpu_lib" "$entry" "$icon" "$toggle" "$login"; do
                if [ -e "$f" ] || [ -L "$f" ]; then
                    printf 'kept %s: no install record found at %s\n' "$f" "$record"
                fi
            done
        fi
        for d in "$lic_dir/wgpu-native" "$lic_dir/blood" "$lic_dir" "$pulse_data" "$lib_dir"; do
            rmdir -- "$d" 2>/dev/null || true
        done
        if linux_remove_dir_if_owned "$cache_root/pulse"; then
            printf 'removed %s\n' "$cache_root/pulse"
            removed_any=1
        fi
        refresh_menu
        if [ "$removed_any" -eq 0 ]; then
            printf 'Pulse is not installed.\n'
        else
            printf 'Your settings in %s/pulse-terminal are kept.\n' "$config"
        fi
        return 0
    fi

    # Decide source mode: local package (--archive), clone build/binary, or download package.
    install_kind=package
    if [ -n "$binary" ]; then
        install_kind=binary
    elif [ -z "$archive" ] && [ -n "$repo" ]; then
        install_kind=build
    fi

    case $bin in
        *[\"\`\$\\]*) die "the path $bin cannot be written into a desktop entry" ;;
    esac
    bin_exec=$(printf '%s' "$bin" | sed 's/%/%%/g')

    # Check CPU and baseline glibc before any download.
    pkg_arch=
    if [ "$install_kind" = package ]; then
        pkg_arch=$(linux_detect_arch)
        linux_check_glibc "${PULSE_MIN_GLIBC:-2.34}"
    fi

    if [ "$install_kind" = build ] || [ "$install_kind" = binary ]; then
        [ -n "$repo" ] || die "run from a Pulse clone when using --binary"
        mkdir -p -- "$repo/.blood"
        work=$(mktemp -d "$repo/.blood/install.XXXXXX")
    else
        work=$(mktemp -d "${TMPDIR:-/tmp}/pulse-install.XXXXXX")
    fi
    stage="$work/stage"
    mkdir -p -- "$stage"
    trap 'rm -rf -- "$work"' EXIT

    if [ "$install_kind" = package ] || [ -n "$archive" ]; then
        if [ -n "$archive" ]; then
            [ -f "$archive" ] && [ -r "$archive" ] || die "$archive is not a readable file"
            tarball=$archive
        else
            tar_name="pulse-linux-$pkg_arch.tar.gz"
            sha_name="$tar_name.sha256"
            api=${PULSE_RELEASE_API:-https://api.github.com/repos/dethrandir/pulse/releases?per_page=10}
            allow_local=0
            case $api in
                http://127.0.0.1:* | http://localhost:*) allow_local=1 ;;
            esac
            json="$work/releases.json"
            if ! fetch_url "$api" "$json" "application/vnd.github+json" "$allow_local"; then
                die "could not fetch release information from $api"
            fi
            parsed=$(parse_release_json "$tar_name" "$sha_name" <"$json" || true)
            if [ -z "$parsed" ]; then
                die "no Linux release package ($tar_name) was found yet"
            fi
            tab=$(printf '\t')
            tag=${parsed%%"$tab"*}
            rest=${parsed#*"$tab"}
            tar_url=${rest%%"$tab"*}
            sha_url=${rest#*"$tab"}
            [ -n "$tar_url" ] && [ -n "$sha_url" ] || die "release metadata is missing download URLs"
            tarball="$work/$tar_name"
            sumfile="$work/$sha_name"
            printf 'downloading Pulse %s...\n' "${tag:-latest}"
            fetch_url "$tar_url" "$tarball" "" "$allow_local" || die "download failed"
            fetch_url "$sha_url" "$sumfile" "" "$allow_local" || die "checksum download failed"
            verify_sha256 "$tarball" "$sumfile" "$tar_name"
        fi

        pkg_root="$work/pkg"
        mkdir -p -- "$pkg_root"
        tar -xzf "$tarball" -C "$pkg_root" || die "could not extract $tarball"

        for req in \
            "$pkg_root/bin/pulse" \
            "$pkg_root/lib/pulse-terminal/libwgpu_native.so" \
            "$pkg_root/assets/pulse.svg" \
            "$pkg_root/licenses/LICENSE" \
            "$pkg_root/licenses/wgpu-native/LICENSE.MIT" \
            "$pkg_root/licenses/wgpu-native/LICENSE.APACHE"; do
            [ -f "$req" ] || die "archive is missing ${req#$pkg_root/}"
        done

        if [ -f "$pkg_root/GLIBC_MIN" ]; then
            min_glibc=$(tr -d ' \t\r\n' <"$pkg_root/GLIBC_MIN")
            [ -n "$min_glibc" ] && linux_check_glibc "$min_glibc"
        fi

        chmod 755 "$pkg_root/bin/pulse" "$pkg_root/lib/pulse-terminal/libwgpu_native.so"
        linux_check_libs "$pkg_root/bin/pulse"

        cp -- "$pkg_root/bin/pulse" "$stage/pulse"
        cp -- "$pkg_root/lib/pulse-terminal/libwgpu_native.so" "$stage/libwgpu_native.so"
        cp -- "$pkg_root/assets/pulse.svg" "$stage/pulse.svg"
    elif [ "$install_kind" = binary ]; then
        [ -f "$binary" ] && [ -x "$binary" ] || die "$binary is not an executable file"
        cp -- "$binary" "$stage/pulse"
        cp -- "$repo/assets/pulse.svg" "$stage/pulse.svg"
    else
        blood=$(command -v blood || true)
        [ -n "$blood" ] || blood=$HOME/.blood/bin/blood
        [ -x "$blood" ] || die "blood was not found, see README.md"
        if [ -z "${BLOOD_CC:-}" ] && [ -x "$HOME/.local/bin/wgpu-clang" ]; then
            BLOOD_CC=$HOME/.local/bin/wgpu-clang
            export BLOOD_CC
        fi
        printf 'building...\n'
        (cd -- "$repo" && "$blood" build -o "$stage/pulse") || die "the build failed"
        cp -- "$repo/assets/pulse.svg" "$stage/pulse.svg"
    fi
    chmod 755 "$stage/pulse"

    cat >"$stage/pulse.desktop" <<E
[Desktop Entry]
Type=Application
Name=Pulse
GenericName=Terminal
GenericName[tr]=Uçbirim
Comment=A terminal with a heartbeat
Comment[tr]=Nabzı olan bir uçbirim
Exec="$bin_exec"
TryExec=$bin
Icon=pulse
Terminal=false
Categories=System;TerminalEmulator;
Keywords=shell;terminal;console;uçbirim;kabuk;
StartupNotify=true
StartupWMClass=pulse
E

    # Check if another shortcut already claims F12 in KDE.
    f12_holder() {
        rc=$config/kglobalshortcutsrc
        if [ -f "$rc" ]; then
            hit=$(awk '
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
            ' "$rc" || true)
            if [ -n "$hit" ]; then
                printf '%s\n' "$hit"
                return 0
            fi
        fi
        for f in "$data"/applications/*.desktop "$data"/kglobalaccel/*.desktop /usr/share/applications/*.desktop /usr/share/kglobalaccel/*.desktop; do
            [ -f "$f" ] && [ "${f##*/}" != pulse-toggle.desktop ] || continue
            if [ -f "$rc" ] && grep -qxF -- "[services][${f##*/}]" "$rc"; then continue; fi
            if grep -qE '^X-KDE-Shortcuts=(.*,)?F12(,|$)' "$f"; then
                printf '%s\n' "${f##*/}"
                return 0
            fi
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
Exec="$bin_exec" toggle
TryExec=$bin
Icon=pulse
Terminal=false
NoDisplay=true
StartupNotify=false
E
    [ -n "$taken" ] || printf 'X-KDE-Shortcuts=F12\n' >>"$stage/pulse-toggle.desktop"

    cat >"$stage/pulse-drop-down.desktop" <<E
[Desktop Entry]
Type=Application
Name=Pulse drop-down
Name[tr]=Pulse açılır uçbirim
Comment=Waits hidden for its key
Comment[tr]=Tuşuna basılana dek gizli bekler
Exec="$bin_exec" --drop-down --hidden
TryExec=$bin
Icon=pulse
Terminal=false
NoDisplay=true
E

    # Build newline-delimited "src<TAB>dest" install manifest.
    # Put libwgpu_native.so before bin/pulse so a new launch never mixes versions.
    tab=$(printf '\t')
    manifest="$work/manifest"
    : >"$manifest"
    if [ -f "$stage/libwgpu_native.so" ]; then
        printf '%s\t%s\n' "$stage/libwgpu_native.so" "$wgpu_lib" >>"$manifest"
    fi
    printf '%s\t%s\n' "$stage/pulse" "$bin" >>"$manifest"
    printf '%s\t%s\n' "$stage/pulse.desktop" "$entry" >>"$manifest"
    printf '%s\t%s\n' "$stage/pulse.svg" "$icon" >>"$manifest"
    printf '%s\t%s\n' "$stage/pulse-toggle.desktop" "$toggle" >>"$manifest"
    if [ "$autostart" = yes ]; then
        printf '%s\t%s\n' "$stage/pulse-drop-down.desktop" "$login" >>"$manifest"
    fi
    if [ -n "${pkg_root:-}" ] && [ -d "$pkg_root/licenses" ]; then
        (cd -- "$pkg_root/licenses" && find . -type f | LC_ALL=C sort) | while IFS= read -r rel; do
            rel=${rel#./}
            printf '%s\t%s\n' "$pkg_root/licenses/$rel" "$lic_dir/$rel" >>"$manifest"
        done
    fi

    # Check every target before modifying any of them.
    while IFS="$tab" read -r src dest; do
        [ -e "$dest" ] || [ -L "$dest" ] || continue
        linux_ours "$dest" "$record" && continue
        [ -f "$dest" ] && [ ! -L "$dest" ] && cmp -s -- "$dest" "$src" && continue
        die "$dest already exists and was not installed by this script (or was changed since). Nothing was touched. Move it away and run again."
    done <"$manifest"

    upgrading=0
    if [ -e "$bin" ]; then
        upgrading=1
    fi

    mkdir -p -- "$pulse_data"
    while IFS="$tab" read -r _src dest; do
        mkdir -p -- "${dest%/*}"
    done <"$manifest"

    # Remove previously installed files that are no longer part of this install (e.g. --no-autostart or package -> clone).
    if [ -f "$record" ]; then
        recorded=$(awk 'length($1) == 64 && $0 ~ /^[0-9a-f]+  / { print substr($0, 67) }' "$record" | sort -u)
        old_ifs=$IFS
        IFS='
'
        for old_f in $recorded; do
            IFS=$old_ifs
            [ -n "$old_f" ] || continue
            if ! awk -F'\t' -v target="$old_f" '$2 == target { found = 1 } END { exit !found }' "$manifest"; then
                case $old_f in
                    "$bin" | "$wgpu_lib" | "$entry" | "$icon" | "$toggle" | "$login" | "$lic_dir"/*)
                        if linux_ours "$old_f" "$record"; then
                            rm -f -- "$old_f"
                            printf 'removed %s\n' "$old_f"
                        fi
                        ;;
                esac
            fi
            IFS='
'
        done
        IFS=$old_ifs
    fi

    # Record old and new hashes until all files are in place so an interrupted run can be repeated.
    {
        cat -- "$record" 2>/dev/null || true
        while IFS="$tab" read -r src dest; do
            printf '%s  %s\n' "$(linux_sum_of "$src")" "$dest"
        done <"$manifest"
    } >"$work/record.pending"
    cp -- "$work/record.pending" "$record.new.$$"
    mv -f -- "$record.new.$$" "$record"

    # Copy beside each target and rename over it so running copies keep their old inodes.
    while IFS="$tab" read -r src dest; do
        tmp="${dest%/*}/.${dest##*/}.new.$$"
        cp -- "$src" "$tmp"
        if [ "$dest" = "$bin" ] || [ "$dest" = "$wgpu_lib" ]; then
            chmod 755 "$tmp"
        else
            chmod 644 "$tmp"
        fi
        mv -f -- "$tmp" "$dest"
        printf 'installed %s\n' "$dest"
    done <"$manifest"

    : >"$work/record.final"
    while IFS="$tab" read -r _src dest; do
        printf '%s  %s\n' "$(linux_sum_of "$dest")" "$dest" >>"$work/record.final"
    done <"$manifest"
    cp -- "$work/record.final" "$record.new.$$"
    mv -f -- "$record.new.$$" "$record"

    for d in "$lic_dir/wgpu-native" "$lic_dir/blood" "$lic_dir" "$lib_dir"; do
        rmdir -- "$d" 2>/dev/null || true
    done
    refresh_menu

    if [ "$install_kind" = package ] || [ -n "$archive" ]; then
        linux_warn_vulkan
    fi

    if [ "$upgrading" -eq 1 ]; then
        printf 'note: open Pulse windows and the drop-down keep the old version until you close them or log in again.\n'
    fi

    if [ -n "$taken" ]; then
        printf 'note: F12 already belongs to %s, so Pulse did not take it. In System Settings, under\n' "$taken"
        printf '      Keyboard, Shortcuts: free F12 there and run this again, or add the command\n'
        printf '      "%s toggle" with a key of your choice.\n' "$bin"
    fi

    case :$PATH: in
        *:"${bin%/*}":*) ;;
        *)
            printf 'note: %s is not in PATH, so typing '\''pulse'\'' will not work until you add it. The menu entry works.\n' "${bin%/*}"
            ;;
    esac
}

main() {
    case $(uname -s) in
        Darwin) mac_main "$@" ;;
        *) linux_main "$@" ;;
    esac
}

main "$@"
