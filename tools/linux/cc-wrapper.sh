#!/bin/sh
# Compiler wrapper for Linux release builds: enables wgpu-native and avoids
# hardcoding /usr/local/lib in the output binary's RUNPATH.
# Blood's package sandbox requires headers to live under a system include path
# such as /usr/local/include, so -L/usr/local/lib is kept for linking only.
set -eu

cc="${PULSE_CLANG:-clang}"

n=$#
i=0
while [ "$i" -lt "$n" ]; do
    a=$1
    shift
    i=$((i + 1))
    case "$a" in
        -Wl,-rpath,/usr/local/lib|-Wl,-rpath=/usr/local/lib)
            continue
            ;;
    esac
    set -- "$@" "$a"
done

exec "$cc" \
    -DUI_LINUX_HAS_WGPU=1 \
    -Wl,-rpath,'$ORIGIN/../lib/pulse-terminal' \
    "$@"
