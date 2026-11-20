#!/bin/sh
# Real guest syscall checks, with no model calls. Requires Zig and the hvf switch.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
run=$here/build/pi-syscalls
mkdir -p "$run"
ZIG_GLOBAL_CACHE_DIR=$run/zig-global ZIG_LOCAL_CACHE_DIR=$run/zig-local \
  zig cc -target aarch64-linux-musl -static -O2 "$here/test/pi-syscalls.c" -o "$run/pi-syscalls"
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" "$run/pi-syscalls=/usr/bin/pi-syscalls"
eval "$(opam env --switch hvf --set-switch)"
gw=${KYKEON_GATEWAY:-192.168.105.1}
solo5-vmnet --allow="$gw/32:18790" -- solo5-hvt --mem=4096 --block:rootfs="$run/rootfs.tar" -- \
  "$here/unikernel/dist/agent.hvt" --stdin-null --console=screen --timeout=15 \
  --cmd=/usr/bin/pi-syscalls >"$run/console.log" 2>&1
rg -F 'pi-syscalls: ok' "$run/console.log"
