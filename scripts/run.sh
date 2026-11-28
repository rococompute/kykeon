#!/bin/sh
# run.sh ROOTFS.tar [unikernel args...]
# Boot the agent unikernel on solo5-hvt (Hypervisor.framework), offline.
# KYKEON_IMAGE selects an isolated build without replacing the installed image.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
rootfs=$1; shift
image=${KYKEON_IMAGE:-"$here/unikernel/dist/agent.hvt"}
. "$here/scripts/toolchain.sh"
# The unikernel declares a network device ("service"), which solo5-vmnet
# attaches: here a host-only network with no NAT and no other guests, so the
# guest reaches nothing (scripts/agent.sh lets it reach the broker).
exec solo5-vmnet --mode=host --isolate -- \
  solo5-hvt --mem=4096 --block:rootfs="$rootfs" -- "$image" "$@"
