#!/bin/sh
# Offline host-only VM, using the actual image's boot policy and syscall path.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
run=$here/build/soma-egress-native
mkdir -p "$run"
stage=$(mktemp -d "$run/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
KYKEON_PRIME_RUN_TOKEN=mat_synthetic_fixture python3 "$here/scripts/prime-payload.py" stage --destination "$stage/root"
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" "$stage/root=/" "$here/test/soma-egress.py=/usr/bin/soma-egress.py"
sh "$here/scripts/run.sh" "$run/rootfs.tar" --stdin-null --console=screen --timeout=30 \
  --allow='10.11.12.13/8:443' --allow='127.0.0.1:22' \
  --cmd='"/opt/prime/python/bin/python3.11 /usr/bin/soma-egress.py"' > "$run/console.log" 2>&1
rg -F 'soma-egress: ok' "$run/console.log"
