#!/bin/sh
# Model-free tests of real kernel policies through the guest Python runtime.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
run=$here/build/soma-kernel-native
mkdir -p "$run"
stage=$(mktemp -d "$run/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
KYKEON_PRIME_RUN_TOKEN=mat_synthetic_fixture python3 "$here/scripts/prime-payload.py" stage --destination "$stage/root"
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" "$stage/root=/" "$here/test/soma-kernel.py=/usr/bin/soma-kernel.py" "$here/test/soma-program.sh=/usr/bin/soma-program.sh"
sh "$here/scripts/run.sh" "$run/rootfs.tar" --stdin-null --console=screen --timeout=30 \
  --cmd='"/opt/prime/python/bin/python3.11 /usr/bin/soma-kernel.py"' > "$run/console.log" 2>&1
rg -F 'soma-kernel: ok' "$run/console.log"
sh "$here/scripts/run.sh" "$run/rootfs.tar" --console=screen --timeout=15 \
  --keys='"wait driver-ready;;type driver-policy\\r;;wait soma-driver: ok"' \
  --cmd='"/opt/prime/python/bin/python3.11 /usr/bin/soma-kernel.py --driver-check"' > "$run/driver-console.log" 2>&1
rg -F 'soma-driver: ok' "$run/driver-console.log"
sh "$here/scripts/run.sh" "$run/rootfs.tar" --stdin-null --console=screen --timeout=30 \
  --cmd='"/bin/sh /usr/bin/soma-program.sh"' > "$run/program-console.log" 2>&1
rg -F 'soma-program: stdout' "$run/program-console.log"
rg -F 'soma-program: stderr' "$run/program-console.log"
rg -F 'soma-program: ok' "$run/program-console.log"
