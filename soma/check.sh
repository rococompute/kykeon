#!/usr/bin/env bash
# Requires the current mirage-mac/Solo5 user-memory toolchain. No models.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SOMA=${SOMA:-soma}
SWITCH=${SOMA_MIRAGE_SWITCH:-kykeon}
WORK=$(mktemp -d)
trap 'rc=$?; if [ "$rc" -ne 0 ]; then tail -n 40 "$WORK"/*.log >&2 || true; fi; if [ "${KEEP:-0}" != 1 ]; then rm -rf "$WORK"; else echo "$WORK"; fi' EXIT
"$ROOT/soma/stage.sh" "$WORK"
cd "$WORK"
SOMA_MIRAGE_SWITCH="$SWITCH" "$SOMA" build main.soma > build.log 2>&1
timeout 30 opam exec --switch="$SWITCH" -- solo5-hvt --mem=4096 --block:guest=guest.img -- main.hvt > boot.log 2>&1
grep -q 'Soma loaded ELF, handled syscalls and resumed two isolated guests' boot.log
# A corrupt ELF must be rejected before entering it.
printf '\000' | dd of=guest.img bs=1 seek=0 conv=notrunc 2>/dev/null
set +e
timeout 30 opam exec --switch="$SWITCH" -- solo5-hvt --mem=4096 --block:guest=guest.img -- main.hvt > bad-elf.log 2>&1
rc=$?
set -e
[ "$rc" = 1 ]
grep -q 'unsupported ELF fixture' bad-elf.log
echo 'Kykeon Soma machine boundary: ok'
