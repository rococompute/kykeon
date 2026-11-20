#!/bin/sh
# Real guest runtime/protocol checks. No model calls and no real credentials.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
run=$here/build/prime-validation/python-regression
mkdir -p "$run"
stage=$(mktemp -d "$run/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
KYKEON_PRIME_RUN_TOKEN=mat_synthetic_fixture python3 "$here/scripts/prime-payload.py" stage --destination "$stage/root"
mkdir -p "$stage/root/home/agent/work"
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" "$stage/root=/" "$here/test/prime-python.py=/usr/bin/prime-python.py"
rm -rf "$stage"
trap - EXIT
eval "$(opam env --switch hvf --set-switch)"
gw=${KYKEON_GATEWAY:-192.168.105.1}
solo5-vmnet --allow="$gw/32:18790" -- solo5-hvt --mem=4096 --block:rootfs="$run/rootfs.tar" -- \
  "$here/unikernel/dist/agent.hvt" --stdin-null --console=raw --timeout=90 \
  --cwd=/home/agent/work --env=OPENBLAS_NUM_THREADS=1 --env=OMP_NUM_THREADS=1 \
  --env=PRIME_AGENT_BASH_SHELL=/bin/sh \
  '--cmd=/opt/prime/python/bin/python3.11\ /usr/bin/prime-python.py' >"$run/console.log" 2>&1
rg -F 'prime-python: ok' "$run/console.log"
