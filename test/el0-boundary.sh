#!/bin/sh
# A hostile guest against the EL0 boundary. No model calls, services or
# credentials: privileged writes and kernel access must trap, and an
# MRS MIDR_EL1 read must be emulated. Boots the agent image and checks the
# guest's own report.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
run=$here/build/el0-boundary
mkdir -p "$run"
stage=$(mktemp -d "$run/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
KYKEON_PRIME_RUN_TOKEN=mat_synthetic_fixture python3 "$here/scripts/prime-payload.py" stage --destination "$stage/root"
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" "$stage/root=/" \
  "$here/test/el0-boundary.py=/usr/bin/el0-boundary.py"
sh "$here/scripts/run.sh" "$run/rootfs.tar" --stdin-null --console=screen --timeout=60 \
  --cmd='"/opt/prime/python/bin/python3.11 /usr/bin/el0-boundary.py"' > "$run/console.log" 2>&1
rg -F 'el0-boundary: ok' "$run/console.log"
