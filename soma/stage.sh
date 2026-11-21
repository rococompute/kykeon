#!/bin/sh
# Generate outside the source tree: native code comes from this checkout,
# without copying the OCaml ELF loader, syscall engine, or scheduler.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
DEST=${1:?usage: stage.sh OUTPUT_DIRECTORY}
mkdir -p "$DEST"
cp "$ROOT/soma/soma.toml" "$ROOT/soma/machine.definition" "$ROOT/soma/main.soma" "$DEST/"
cat "$ROOT/unikernel/lx/lx_stubs.c" "$ROOT/soma/machine_adapter.c" > "$DEST/machine.c"
python3 "$ROOT/soma/guest_fixture.py" "$DEST/guest.img"
