#!/usr/bin/env bash
set -euo pipefail
base=/home/zucc/rococompute
cd "$base/agents/kernel-guest-services/kykeon"
python3 - <<'PY'
from pathlib import Path
from hashlib import sha256
import json,shlex
lx=Path('unikernel/lx')
def sha(path):
    return sha256(path.read_bytes()).hexdigest()
def receipt(module):
    return Path('build') / f'soma-{module}.json'
def verify(module):
    data=json.loads(receipt(module).read_text())
    for field,folder in [('source',Path('soma')),('products',lx)]:
        for name,expected in data[field].items():
            assert sha(folder/name)==expected,name
    return data
for name in ('kernel_wait_root','kernel_wait','kernel_service_provider','kernel_system','kernel_signal_provider','kernel_syscall_providers'):
    prior=Path('../../../agents/after-eighth-wave/kykeon')/receipt(name)
    assert receipt(name).read_bytes()==prior.read_bytes(),name
    verify(name)
current=verify('kernel_guest_services')
assert current['assumptions']==['Corelib.Numbers.Cyclic.Int63.PrimInt63.int']
assert set(current['properties'])=={'service_wait_has_no_ready_value','service_wait_borrows_deadline_and_thread'}
for line in (lx/'kernel_guest_services_native_callables.manifest').read_text().splitlines()[1:]:
    name,source,source_sha,product,product_sha=shlex.split(line)
    assert sha(Path('soma')/source)==source_sha and sha(lx/product)==product_sha
    if name=='kernel_wait_root_primitives.labelled_wait':
        assert '?deadline:' in (lx/product).read_text()
        break
else:
    raise AssertionError('Missing labelled wait schema')
binding=(lx/'kernel_guest_services_bindings.ml').read_text()
assert '?deadline:' in binding
assert 'Kernel_wait_root.futex_setup' in binding and 'Kernel_service_provider.make' in binding
kernel=(lx/'kernel.ml').read_text()
for leaf in ('suspend wait_until','futex Guest.get_u32','system real_s'):
    assert f'Kernel_guest_services.{leaf}' in kernel
rule=next(line for line in Path('unikernel/Makefile').read_text().splitlines()
          if line.startswith('lx/kernel_guest_services.ml:'))
for name in current['source']:
    assert name in rule,name
print('Six existing system/wait/futex/signal/syscall receipts unchanged.')
print('Verified',len(current['source']),'inputs,',len(current['products']),'products and two new contracts.')
print('Checked production routes, preserved provider leaves and native wait labels.')
PY
cd unikernel
mk=(make -q -o ../soma/generate-allocator.py -o lx/kernel_wait_root.ml -o lx/kernel_service_provider.ml)
"${mk[@]}" lx/kernel_guest_services.ml
for input in ../soma/kernel_guest_services.soma ../soma/kernel_guest_services.exp ../soma/kernel_guest_services_native.definition lx/kernel_wait_root.mli lx/kernel_service_provider.mli; do
    status=0
    "${mk[@]}" -W "$input" lx/kernel_guest_services.ml || status=$?
    test "$status" -eq 1
done
echo "Make detects stale Source, contracts, native schema and policy interfaces."
