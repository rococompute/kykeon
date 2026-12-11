#!/bin/sh
# run.sh ROOTFS.tar [unikernel args...]
# Boot the agent unikernel on solo5-hvt with an offline network attachment.
# KYKEON_IMAGE selects an isolated build without replacing the installed image.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
rootfs=$1; shift
image=${KYKEON_IMAGE:-"$here/unikernel/dist/agent.hvt"}
# KYKEON_ROOTFS_SECTOR_SIZE optionally selects the HVT block sector size in bytes.
# Preserve explicit Mirage mode arguments, including IPv6-only guest tests.
explicit_mode=0
for arg do
  case "$arg" in
    --ipv4-only|--ipv4-only=*|--ipv6-only|--ipv6-only=*) explicit_mode=1; break ;;
  esac
done
if [ "$explicit_mode" = 0 ] && [ "${KYKEON_GUEST_ABI:-mirage}" = mirage ]; then
  . "$here/scripts/guest-network.sh"
  set -- "--ipv4-only=$ipv4_only" "$@"
fi
set -- -- "$image" "$@"
if [ -n "${KYKEON_ROOTFS_SECTOR_SIZE:-}" ]; then
  set -- "--block-sector-size:rootfs=$KYKEON_ROOTFS_SECTOR_SIZE" "$@"
fi
set -- "--mem=${KYKEON_GUEST_MEMORY_MIB:-4096}" "--block:rootfs=$rootfs" "$@"
if [ "$(uname -s)" = Linux ]; then
  exec python3 "$here/scripts/run-hvt-offline.py" service "${AGORA_COMPUTE_HVT:-${KYKEON_HVT:-solo5-hvt}}" \
    "$@"
fi
. "$here/scripts/toolchain.sh"
if [ -d "/Library/Application Support/Solo5Compute" ]; then
  KYKEON_HVT="/Library/Application Support/Solo5Compute/solo5-hvt"
fi
KYKEON_HVT=${AGORA_COMPUTE_HVT:-${KYKEON_HVT:-solo5-hvt}}
# Interactive browsers get a separate web policy. Other guests default to host-only.
if [ "${KYKEON_BROWSER_WEB:-0}" = 1 ] || [ -n "${KYKEON_VMNET_PEER:-}" ]; then
  peer=${KYKEON_VMNET_PEER:-${KYKEON_GATEWAY:-192.168.105.1}}
  policy=--no-dns
  vmnet=${KYKEON_VMNET:-solo5-vmnet}
  if [ "${KYKEON_BROWSER_WEB:-0}" = 1 ]; then
    policy=--public-web
    if [ -z "${KYKEON_VMNET:-}" ] && [ -x "$here/build/local-solo5/tenders/vmnet/solo5-vmnet" ]; then
      vmnet="$here/build/local-solo5/tenders/vmnet/solo5-vmnet"
    fi
  fi
  set -- -- "${KYKEON_HVT:-solo5-hvt}" "$@"
  if [ -n "${KYKEON_VMNET_PEER:-}" ] || [ -n "${KYKEON_CDP_PORT:-}" ]; then
    : "${KYKEON_CDP_PORT:?a paired browser requires a CDP port}"
    set -- "--tcp-owner=$peer:$KYKEON_CDP_PORT" "--serve-tcp=$KYKEON_CDP_PORT" "$@"
  fi
  if [ -n "${KYKEON_CDP_RELAY:-}" ]; then
    set -- "--connect-tcp=$KYKEON_CDP_RELAY" "$@"
  fi
  if [ -n "${KYKEON_BROWSER_PREVIEW:-}" ]; then
    set -- "--connect-tcp=$KYKEON_BROWSER_PREVIEW" "$@"
  fi
  exec "$vmnet" "$policy" "$@"
fi
exec solo5-vmnet --mode=host --isolate -- \
  "${KYKEON_HVT:-solo5-hvt}" "$@"
