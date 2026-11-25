#!/usr/bin/env bash
set -euo pipefail
root=/home/zucc/rococompute
source "$root/.coordination/env.sh"
candidate="$root/agents/soma-callback-pair/soma"
revision=1ce721396
test "$(git -C "$candidate" rev-parse --short=9 HEAD)" = "$revision"
test -z "$(git -C "$candidate" status --porcelain)"
export SOMA="$candidate/_build/install/default/bin/soma"
checkout="$root/agents/shell-mutual-integration/kykeon"
cd "$checkout"
tmp=$(mktemp -d "$root/.coordination/shell-mutual-receipts.XXXXXXXX")
for module in shell_interpreter shell_lines shell_command_tools kernel_runtime_slots kernel_program_provider kernel_file_providers kernel_exec_elf shell_mutual_entry; do
  cp "build/soma-$module.json" "$tmp"
  python3 soma/generate-allocator.py --module "$module"
  cmp "build/soma-$module.json" "$tmp/soma-$module.json"
  printf 'Exact compatible receipt for %s\n' "$module"
done
targets=()
for suite in shell_interpreter_test shell_command_envelope_test shell_compat_arguments_test shell_test; do
  for extension in exe bc; do
    targets+=("lx/test/$suite.$extension")
  done
done
opam exec --switch=kykeon-host -- dune build --root unikernel --workspace "$KYKEON_HOST_WORKSPACE" --profile release -j2 "${targets[@]}"
cd unikernel
for target in "${targets[@]}"; do
  echo "Testing $target"
  if [[ $target == lx/test/shell_test.* ]]; then
    opam exec --switch=kykeon-host -- "_build/default/$target" lx/test/*.sh
  else
    opam exec --switch=kykeon-host -- "_build/default/$target"
  fi
done
bash "$root/.coordination/logs/production-lx-typecheck.sh" "$checkout"
echo "Exact integrated Shell mutual entry verified with $revision"
