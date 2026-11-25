#!/usr/bin/env bash
set -euo pipefail
root=/home/zucc/rococompute
source "$root/.coordination/env.sh"
integration="$root/agents/next-integration/kykeon"
cd "$integration"
base=$(git -C "$root/kykeon" rev-parse HEAD)
revision=$(git rev-parse HEAD)
make -C unikernel config.ml SOMA="$SOMA"
cmp unikernel/config.ml "$root/.coordination/mirage-config-contract.Brju7F4M/generated.ml"
reuse=0
if [[ ${1:-} == --reuse-extraction ]]; then reuse=1; shift; fi
module_pairs=(
 kernel_io:kernel-object-entry kernel_object_io:kernel-object-entry
 kernel_program_provider:kernel-program-public
 kernel_runtime_slots:kernel-runtime-startup
 shell_command_tools:shell-utility-arms
 kernel_clone:kernel-creation-api kernel_creation_provider:kernel-creation-api
 kernel_image_logging:kernel-image-logs
 "$@"
)
for pair in "${module_pairs[@]}"; do
  module=${pair%%:*}
  private=${pair#*:}
  if (( reuse == 0 )); then python3 soma/generate-allocator.py --module "$module"; fi
  cmp "build/soma-$module.json" "$root/agents/$private/kykeon/build/soma-$module.json"
done
make -C unikernel boot_outer_arguments.ml boot_outer_net.ml boot_outer_setup.ml boot_outer_services.ml \
  boot_outer_execution.ml boot_outer_logging.ml unikernel.ml SOMA="$SOMA"
bash "$root/.coordination/logs/boot-outer-production-typecheck.sh" "$integration" --outer
python3 - "$base" "${module_pairs[@]}" <<'PY'
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys

for pair in sys.argv[2:]:
    module = pair.split(':', 1)[0]
    receipt = json.loads(Path(f'build/soma-{module}.json').read_text())
    trusted = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}
    if module == 'textutil_diff_command':
        previous = json.loads(Path('../../../kykeon/build/soma-textutil_diff_command.json').read_text())
        trusted = set(previous['assumptions'])
        assert receipt['assumptions'] == previous['assumptions']
        assert all(receipt['properties'][name] == pair for name, pair in previous['properties'].items())
    assert set(receipt['assumptions']) <= trusted, (module, receipt['assumptions'])
    previous_path = Path(f'../../../kykeon/build/soma-{module}.json')
    if previous_path.is_file():
        previous = json.loads(previous_path.read_text())
        assert receipt['assumptions'] == previous['assumptions'], module
        assert all(receipt['properties'].get(name) == pair for name, pair in previous['properties'].items()), module
    for key, directory in [('source', Path('soma')), ('products', Path('unikernel/lx'))]:
        for name, digest in receipt[key].items():
            assert sha256((directory / name).read_bytes()).hexdigest() == digest, (module, key, name)
    print(f'{module} verified {len(receipt["source"])} sources, {len(receipt["products"])} products and {len(receipt["properties"])} local contracts')
diff = subprocess.check_output(['git', 'diff', '-z', '--name-status', '--find-renames=100%', sys.argv[1], 'HEAD']).decode().split('\0')
entries = iter(diff[:-1])
for status in entries:
    source = next(entries)
    if status == 'R100':
        frozen = next(entries)
        assert Path(frozen).read_bytes() == subprocess.check_output(['git', 'show', f'{sys.argv[1]}:{source}'])
        print(f'Exact frozen {source} at {frozen}')
PY
python3 - <<'AUDIT'
from pathlib import Path
import ast
import json
import re
import subprocess

def production(tree):
    names = subprocess.check_output(['git', 'ls-tree', '-r', '--name-only', tree], text=True)
    return {Path(name) for name in names.splitlines()
            if name.startswith('unikernel/') and name.endswith(('.ml', '.mli'))
            and 'test' not in Path(name).parts}

generator = Path('soma/generate-allocator.py').read_text()
assignments = {node.targets[0].id: node.value for node in ast.parse(generator).body
               if isinstance(node, ast.Assign) and isinstance(node.targets[0], ast.Name)}
foreign = ast.literal_eval(assignments['FOREIGN_SOURCES'])
dependencies = ast.literal_eval(assignments['DEPENDENCIES'])
modules = assignments['MODULES']
products = {ast.literal_eval(key): ast.literal_eval(value.elts[0])
            for key,value in zip(modules.keys,modules.values)}
current = production('HEAD')
generated = set(products.values())
for receipt in Path("build").glob("soma-*.json"):
    record = json.loads(receipt.read_text())
    generated.update(Path(name).stem for name in record["products"] if name.endswith((".ml", ".mli")))
retired = {path.stem.capitalize() for path in production('4e91e5c') - current
           if path.stem not in generated}
if retired:
    reference = re.compile(r'\b(?:' + '|'.join(map(re.escape, sorted(retired))) + r')\b')
    for source in sorted(current):
        assert not reference.search(source.read_text()), f'retired module name still in production {source}'

rule_entries = re.findall(r'^lx/([^/]+)\.(?:ml|rendered): (.*)$', Path('unikernel/Makefile').read_text(), re.M)
rules = {}
for target, prerequisites in rule_entries:
    assert target not in rules, ('duplicate Make prerequisite rule', target)
    rules[target] = set(prerequisites.split())
root_rules = {"sed_root_runtime": "sed", "elf_root_runtime": "elf", "pinbox_root_runtime": "pinbox", "textutil_root_runtime": "textutil"}
for name, schemas in foreign.items():
    for schema in schemas:
        assert f'../soma/{schema}' in rules[root_rules.get(name, products[name])], (name, schema)
for name, imports in dependencies.items():
    for child in imports:
        for schema in foreign.get(child, ()):
            assert schema in foreign.get(name, ()), (name, child, schema)

print('Production module references and native schema Make prerequisites passed')
AUDIT
frozen_sources=(
  "e590e9769c20a4eb7e0f5d12b203931c35a3d998173e899f4abba2b180e74c16 unikernel/lx/test/ocaml_kernel_descriptor_api_original.txt"
  "5451345e9d1b19b21bf3be163a55c43eadad5f9f47c92559bdfa7d9e760301ae unikernel/lx/test/ocaml_kernel_route_logs_original.txt"
  "6f7f8c197d8dd28d95901924844a9744a3a38cb99312cbf0099794b0dce7627d unikernel/lx/test/ocaml_shell_text_provider_original.txt"
  "c6561ca15558174d4601945f9e5515f5459ce3ad056254b19c490cd14e11414c unikernel/lx/test/ocaml_shell_command_envelope_provider_original.txt"
  "df4b5dd9276ab8bf72676d1a880a63175f326dfd12f298b5b8fd466abd476dba unikernel/lx/test/ocaml_kernel_program_provider_original.txt"
  "9f37dd5e079963e4d683a137355e3320a7914eae2df7a04b1c6e05bf59b5406c unikernel/lx/test/ocaml_kernel_flow_provider_original.txt"
  "4de0fbafc877f4a3870e54a44135900c85e8389082066424f57ed7d6f75fd318 unikernel/lx/test/ocaml_kernel_process_live_original.txt"
  "855a0d85a44faba6cc169427a69b65237a25d79ed7632aac5afdcc890208cec0 unikernel/lx/test/ocaml_shell_patch_provider_original.txt"
  "a3676b5378a125b38e36db50ce9c31827a93ee463bcb2f3fdb4187a9c7893c14 unikernel/lx/test/ocaml_kernel_io_effect_provider_original.txt"
  "f31fb60034ce8480bb52c98e4fe54e3b2b77275e38c3590158af020f8e4f16b9 unikernel/lx/test/ocaml_kernel_event_providers_original.txt"
  "6ccb82ea19970011ea5d129946069031d4f63e98ebc7e146afa3a5fef69fc605 unikernel/lx/test/ocaml_kernel_transport_provider_original.txt"
  "7141f89de8bb1c4976e33cd727e528717ac2c39b7ebf099e4273fe4d2a873fc2 unikernel/lx/test/ocaml_kernel_service_provider_original.txt"
  "7aed0aebb0b100e65bb7f39b697d314244e7037e254d94768dc1ac0f1e2a48dc unikernel/lx/test/ocaml_syscall_root_reference.ml"
  "4c973c30c38e6f11bcc5d872bee5bc40409f47106147c715b2c4faf999579a32 unikernel/lx/test/ocaml_kernel_image_provider_original.txt"
  "279a59fa1aa5252b8cfbd8e1f39ac4dc6943b488d41ace378d6d12362c851a40 unikernel/lx/test/ocaml_kernel_mapping_provider_original.txt"
  "06e5dd4a598f6657502aa52d89364dd78e25f948a6c46553654f7199e3a567bb unikernel/lx/test/ocaml_shell_scanner_provider_original.txt"
)
exclusions=()
for frozen in "${frozen_sources[@]}"; do
  read -r digest path <<< "$frozen"
  exclusions+=(":(exclude)$path")
  git -c core.whitespace=-blank-at-eof diff --check "$base" HEAD -- "$path"
  printf '%s  %s\n' "$digest" "$path" | sha256sum --check
done
git diff --check "$base" HEAD -- . "${exclusions[@]}"
printf '%s  %s\n' 5dd20103ccc630425f2d1d02c4f641b0a24451d2c975bdd809874f98960d83c1 unikernel/lx/test/ocaml_shell_run_script_reference.txt | sha256sum --check
git diff --exit-code --diff-filter=MD 4e91e5c HEAD -- 'unikernel/lx/test/ocaml*reference.ml'
opam exec --switch=kykeon-host -- dune build --root unikernel --workspace "$KYKEON_HOST_WORKSPACE" --profile release -j2 @lx/test/all
echo "Linux host preflight passed at $revision"
opam exec --switch=kykeon-host -- dune build --root unikernel --workspace "$KYKEON_HOST_WORKSPACE" --profile release -j2 @lx/test/runtest
test "$(git rev-parse HEAD)" = "$revision"
echo "Linux host tests passed at $revision"
