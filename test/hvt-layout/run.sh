#!/bin/sh
# Use the configured Linux HVT tools from PATH in an isolated output directory.
set -eu
if [ "$#" -ne 1 ]; then
  echo "usage: $0 OUTPUT_PARENT" >&2
  exit 2
fi
fixture=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
here=$(CDPATH= cd -- "$fixture/../.." && pwd)
run=$(mktemp -d "$1/hvt-layout.XXXXXX")
cd "$run"
export TMPDIR="$PWD"
echo "HVT layout results: $PWD"
solo5-elftool gen-manifest "$fixture/manifest.json" manifest.c
aarch64-solo5-none-static-cc -c "$fixture/probe.c" -o probe.o
aarch64-solo5-none-static-cc -c manifest.c -o manifest.o
aarch64-solo5-none-static-cc -z solo5-abi=hvt -z solo5-text-start=0xc0000000 \
  probe.o manifest.o -o probe.hvt
"$here/scripts/mkrootfs.sh" "$PWD/rootfs.tar"
KYKEON_IMAGE="$PWD/probe.hvt" timeout --kill-after=3 15 "$here/scripts/run.sh" \
  "$PWD/rootfs.tar" > console.log 2>&1
grep -Fx 'Asahi HVT disk, network and Kykeon image layout passed' console.log
