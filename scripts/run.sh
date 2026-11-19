#!/bin/sh
# run.sh ROOTFS.tar [unikernel args...]
# Boot the agent unikernel on solo5-hvt (Hypervisor.framework).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
rootfs=$1; shift
eval "$(opam env --switch hvf --set-switch)"
exec solo5-hvt --mem=4096 --block:rootfs="$rootfs" -- "$here/unikernel/dist/agent.hvt" "$@"
