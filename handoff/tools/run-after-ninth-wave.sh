#!/usr/bin/env bash
set -euo pipefail
root=/home/zucc/rococompute
source "$root/.coordination/env.sh"
cd "$root"
integration=agents/next-integration/kykeon
staging=agents/after-ninth-wave/kykeon
published=$(git -C kykeon rev-parse HEAD)
rg -qx "GitHub verified $published" .coordination/logs/published-after-eighth-wave.log
rg -q '^812 handwritten production lines in 2 files with 0 adapters$' .coordination/logs/published-after-eighth-wave.log
git -C "$integration" merge-base --is-ancestor "$published" HEAD
[[ "$(git -C soma rev-parse HEAD)" == dc5ec9f5a3122d9540e512ce71b483a7f99aa7ef ]]
rg -q '^PASS: malformed algebraic groups' .coordination/logs/published-native-mutable-projection.log
test -z "$(git -C "$staging" status --porcelain)"
git -C "$integration" fetch "$(realpath "$staging")" after-ninth-wave
git -C "$integration" merge --ff-only FETCH_HEAD
mapfile -t names < <(sed -n '/module_pairs=(/,/^)/p' .coordination/logs/after-ninth-wave-gate.sh |
  tr ' ' '\n' | sed -nE 's/^([a-z0-9_]+):[a-z0-9-]+$/\1/p')
python3 .coordination/copy-selected-receipts.py "$staging" "$integration" "${names[@]}" --schema-list
bash .coordination/logs/after-ninth-wave-gate.sh "$@"
