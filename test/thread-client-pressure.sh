#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/root/usr/bin"
python3 "$here/scripts/thread/build.py" "$scratch/root/usr/bin/thread"
zig cc -target aarch64-linux-musl -static -Os -s -Wl,--image-base=0x3000000 \
    "$here/test/thread-client-pressure.c" -o "$scratch/root/usr/bin/pressure"
KYKEON_JJ=0 KYKEON_BUILD_MEMORY_MIB=4096 "$here/scripts/agent.sh" sh \
    --rootfs-dir "$scratch/root" --timeout 30 --logs warning -- -c /usr/bin/pressure \
    > "$scratch/console" 2>&1 || { cat "$scratch/console"; exit 1; }
grep -F 'open /home/agent/.thread/plan: no such file' "$scratch/console" >/dev/null
grep -F 'thread client started under pressure' "$scratch/console" >/dev/null
