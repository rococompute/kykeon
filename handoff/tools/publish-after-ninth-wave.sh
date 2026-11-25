#!/usr/bin/env bash
set -euo pipefail
root=/home/zucc/rococompute
source "$root/.coordination/env.sh"
integration="$root/agents/next-integration/kykeon"
canonical="$root/kykeon"
revision=$(git -C "$integration" rev-parse HEAD)
rg -qx "Linux host tests passed at $revision" "$root/.coordination/logs/after-ninth-wave-full.log"
test "$(git -C "$integration" rev-parse HEAD)" = "$revision"
test -z "$(git -C "$integration" status --porcelain)"
test -z "$(git -C "$canonical" status --porcelain)"
git -C "$integration" push origin "$revision:refs/heads/soma-rewrite"
git -C "$canonical" fetch origin soma-rewrite
git -C "$canonical" merge --ff-only origin/soma-rewrite
test "$(git -C "$canonical" ls-remote origin refs/heads/soma-rewrite | cut -f1)" = "$revision"
echo "GitHub verified $revision"
cd "$canonical"
make -C unikernel config.ml SOMA="$SOMA"
cmp unikernel/config.ml "$root/.coordination/mirage-config-contract.Brju7F4M/generated.ml"
mapfile -t module_names < <(sed -n '/module_pairs=(/,/^)/p' "$root/.coordination/logs/after-ninth-wave-gate.sh" |
  tr ' ' '\n' | sed -nE 's/^([a-z0-9_]+):[a-z0-9-]+$/\1/p')
module_names+=("$@")
python3 "$root/.coordination/copy-selected-receipts.py" "$integration" "$canonical" "${module_names[@]}" --schema-list
make -C unikernel boot_outer_arguments.ml boot_outer_net.ml boot_outer_setup.ml boot_outer_services.ml \
  boot_outer_execution.ml boot_outer_logging.ml unikernel.ml SOMA="$SOMA"
flock "$ROCO_HEAVY_LOCK" bash -c '
set -euo pipefail
integration=$1
shift
for module in "$@"; do
  python3 soma/generate-allocator.py --module "$module"
  cmp "build/soma-$module.json" "$integration/build/soma-$module.json"
done
' _ "$integration" "${module_names[@]}"

python3 "$root/.coordination/logs/audit-canonical-receipts.py" "$canonical"
test -z "$(git status --porcelain)"
