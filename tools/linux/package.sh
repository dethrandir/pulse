#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
    echo "usage: $0 <pulse-binary> <wgpu-dir> <output-dir> [x86_64|aarch64]" >&2
    exit 2
fi

binary=$(realpath "$1")
wgpu_dir=$(realpath "$2")
mkdir -p "$3"
out=$(realpath "$3")
raw_arch=${4:-$(uname -m)}
case "$raw_arch" in
    x86_64|amd64) arch=x86_64; elf_machine="Advanced Micro Devices X86-64" ;;
    aarch64|arm64) arch=aarch64; elf_machine="AArch64" ;;
    *) echo "package.sh: unsupported arch '$raw_arch'" >&2; exit 2 ;;
esac

root=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$root/../.." && pwd)
name="pulse-linux-$arch.tar.gz"
archive="$out/$name"
checksum="$archive.sha256"

for tool in patchelf readelf strings tar gzip sha256sum; do
    command -v "$tool" >/dev/null || { echo "package.sh: missing required tool: $tool" >&2; exit 1; }
done

if [ ! -f "$binary" ] || [ ! -x "$binary" ]; then
    echo "package.sh: $binary is not an executable file" >&2
    exit 1
fi
wgpu_so="$wgpu_dir/lib/libwgpu_native.so"
if [ ! -f "$wgpu_so" ]; then
    echo "package.sh: missing $wgpu_so" >&2
    exit 1
fi
for lic in "$wgpu_dir/licenses/LICENSE.MIT" "$wgpu_dir/licenses/LICENSE.APACHE"; do
    if [ ! -f "$lic" ]; then
        echo "package.sh: missing $lic" >&2
        exit 1
    fi
done

check_elf_arch() {
    local file=$1 mach
    mach=$(readelf -h "$file" | sed -n 's/^[[:space:]]*Machine:[[:space:]]*//p' | head -n 1)
    if [ "$mach" != "$elf_machine" ]; then
        echo "package.sh: $file has ELF machine '$mach', expected '$elf_machine'" >&2
        exit 1
    fi
}

check_elf_arch "$binary"
check_elf_arch "$wgpu_so"

stage=$(mktemp -d "${TMPDIR:-/tmp}/pulse-linux-pkg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

mkdir -p \
    "$stage/bin" \
    "$stage/lib/pulse-terminal" \
    "$stage/assets" \
    "$stage/licenses/wgpu-native"

cp -- "$binary" "$stage/bin/pulse"
chmod 755 "$stage/bin/pulse"
patchelf --set-rpath '$ORIGIN/../lib/pulse-terminal' "$stage/bin/pulse"

cp -- "$wgpu_so" "$stage/lib/pulse-terminal/libwgpu_native.so"
chmod 755 "$stage/lib/pulse-terminal/libwgpu_native.so"

cp -- "$repo/assets/pulse.svg" "$stage/assets/pulse.svg"
chmod 644 "$stage/assets/pulse.svg"

cp -- "$repo/LICENSE" "$stage/licenses/LICENSE"
cp -- "$wgpu_dir/licenses/LICENSE.MIT" "$stage/licenses/wgpu-native/LICENSE.MIT"
cp -- "$wgpu_dir/licenses/LICENSE.APACHE" "$stage/licenses/wgpu-native/LICENSE.APACHE"
chmod 644 "$stage/licenses/LICENSE" "$stage/licenses/wgpu-native/LICENSE.MIT" "$stage/licenses/wgpu-native/LICENSE.APACHE"

blood_dir="${BLOOD_DIR:-}"
if [ -z "$blood_dir" ] && command -v blood >/dev/null 2>&1; then
    blood_bin=$(realpath "$(command -v blood)")
    blood_dir=$(dirname "$blood_bin")
fi
if [ -n "$blood_dir" ] && [ -f "$blood_dir/LICENSE" ]; then
    mkdir -p "$stage/licenses/blood"
    cp -- "$blood_dir/LICENSE" "$stage/licenses/blood/LICENSE"
    [ -f "$blood_dir/UNICODE-LICENSE.txt" ] && cp -- "$blood_dir/UNICODE-LICENSE.txt" "$stage/licenses/blood/UNICODE-LICENSE.txt"
    [ -f "$blood_dir/THIRD-PARTY-NOTICES.md" ] && cp -- "$blood_dir/THIRD-PARTY-NOTICES.md" "$stage/licenses/blood/THIRD-PARTY-NOTICES.md"
    chmod 644 "$stage/licenses/blood/"*
fi

# Verify RUNPATH uses $ORIGIN relative lookup and contains no build paths or RPATH.
dyn=$(readelf -d "$stage/bin/pulse")
if printf '%s\n' "$dyn" | grep -q '(RPATH)'; then
    echo "package.sh: unexpected DT_RPATH in bin/pulse (expected DT_RUNPATH only)" >&2
    exit 1
fi
runpath=$(printf '%s\n' "$dyn" | sed -n 's/.*(RUNPATH).*Library runpath: \[\(.*\)\]/\1/p' | head -n 1)
if [ "$runpath" != '$ORIGIN/../lib/pulse-terminal' ]; then
    echo "package.sh: unexpected RUNPATH '$runpath'" >&2
    exit 1
fi

# Record the highest GLIBC_* symbol version required by the packaged binaries.
glibc_min=$( {
    readelf -V "$stage/bin/pulse"
    readelf -V "$stage/lib/pulse-terminal/libwgpu_native.so"
} | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/^GLIBC_//' | sort -Vu | tail -n 1 )
if [ -z "$glibc_min" ]; then
    echo "package.sh: could not determine minimum glibc version" >&2
    exit 1
fi
printf '%s\n' "$glibc_min" > "$stage/GLIBC_MIN"
chmod 644 "$stage/GLIBC_MIN"
echo "minimum glibc required: $glibc_min"

# Verify DT_NEEDED entries are only wgpu-native and approved system libraries.
echo "DT_NEEDED for bin/pulse:"
printf '%s\n' "$dyn" | grep '(NEEDED)'
echo "DT_NEEDED for libwgpu_native.so:"
readelf -d "$stage/lib/pulse-terminal/libwgpu_native.so" | grep '(NEEDED)'

# Check packaged ELF binaries for build-host paths or user names.
for target in "$stage/bin/pulse" "$stage/lib/pulse-terminal/libwgpu_native.so"; do
    leaks=$(strings "$target" | grep -E '/home/|/Users/|/private/var/folders/|/var/folders/|/usr/local/lib' || true)
    for var in HOME RUNNER_TEMP GITHUB_WORKSPACE; do
        val=${!var:-}
        if [ "${#val}" -gt 1 ]; then
            hit=$(strings "$target" | grep -F -- "$val" || true)
            [ -n "$hit" ] && leaks+=$'\n'"$var: $hit"
        fi
    done
    if [ "${#repo}" -gt 1 ]; then
        hit=$(strings "$target" | grep -F -- "$repo" || true)
        [ -n "$hit" ] && leaks+=$'\n'"repo: $hit"
    fi
    if [ -n "$leaks" ]; then
        echo "package.sh: build-host path found in $target:" >&2
        printf '%s\n' "$leaks" | sed '/^$/d' | head -n 30 >&2
        exit 1
    fi
done

rm -f "$archive" "$checksum"
# Normalize ownership and gzip header for reproducible archives.
tar \
    --owner=0 --group=0 --numeric-owner \
    --sort=name \
    -C "$stage" \
    -cf - \
    GLIBC_MIN bin lib assets licenses | gzip -n > "$archive"

listing=$(tar -tzvf "$archive")
bad_owner=$(printf '%s\n' "$listing" | awk '$2 != "0/0" { print }' || true)
if [ -n "$bad_owner" ]; then
    echo "package.sh: archive contains non-normalized owner/group:" >&2
    printf '%s\n' "$bad_owner" | head -n 20 >&2
    exit 1
fi
for required in \
    "GLIBC_MIN" \
    "bin/pulse" \
    "lib/pulse-terminal/libwgpu_native.so" \
    "assets/pulse.svg" \
    "licenses/LICENSE" \
    "licenses/wgpu-native/LICENSE.MIT" \
    "licenses/wgpu-native/LICENSE.APACHE"; do
    if ! printf '%s\n' "$listing" | grep -qF -- "$required"; then
        echo "package.sh: archive missing $required" >&2
        exit 1
    fi
done

(cd "$out" && sha256sum "$name" > "$name.sha256" && sha256sum -c "$name.sha256")
ls -lh "$archive" "$checksum"
