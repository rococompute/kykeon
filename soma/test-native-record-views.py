#!/usr/bin/env python3
"""Real extraction gates for typed record views, original proofs and alias artifacts."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    actual_compiler = generation.compiler()
    cases = ('missing', 'wrong-target', 'product-digest', 'abi-digest', 'upstream-source',
             'policy-proof', 'policy-inventory', 'policy-assumptions', 'prefix-source', 'prefix-bytes')
    for module in ('mem_public', 'stubs_public'):
        policy = generation.PUBLIC_RECORD_VIEWS[module][0]
        for case in cases:
            with tempfile.TemporaryDirectory(prefix='kykeon-record-view-gate-') as temporary:
                root = Path(temporary)
                source = root / 'soma'
                output = root / 'output'
                source.mkdir()
                output.mkdir()
                (root / 'build').mkdir()
                names = {name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                         for suffix in ('.soma', '.exp')}
                names.update(generation.FOREIGN_SOURCES.get(module, ()))
                for producer in (policy, module + '_types'):
                    receipt_file = ROOT / ('build/soma-' + producer + '.json')
                    receipt = json.loads(receipt_file.read_text())
                    (root / 'build' / receipt_file.name).write_bytes(receipt_file.read_bytes())
                    names.update(receipt['source'])
                    for product in receipt['products']:
                        (output / product).write_bytes((ROOT / 'unikernel/lx' / product).read_bytes())
                for name in names:
                    (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
                wrapper = None
                if case == 'missing':
                    file = source / (module + '.soma')
                    file.write_text('\n'.join(l for l in file.read_text().splitlines() if not l.startswith('OCaml Native Record View')) + '\n')
                    expected = 'Missing checked native record view'
                elif case in ('wrong-target', 'product-digest', 'abi-digest'):
                    expected = {'wrong-target': 'Unexpected checked native record view inventory',
                        'product-digest': 'Native record view complete products differ',
                        'abi-digest': 'Native record view ABI identity differs'}[case]
                    index = {'wrong-target': 5, 'product-digest': 7, 'abi-digest': 9}[case]
                    value = 'Other.record' if case == 'wrong-target' else '0' * 64
                    # This test-only shim corrupts metadata after real compilation.
                    # It creates no OCaml source or runtime logic.
                    wrapper = root / 'compiler'
                    wrapper.write_text('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                        + 'args=sys.argv[1:]\nrc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                        + 'if rc==0 and args and args[0]=="extract":\n'
                        + ' p=Path(args[args.index("-o")+1])/"native_record_views.manifest"\n'
                        + ' lines=p.read_text().splitlines();row=shlex.split(lines[1]);row[' + str(index) + ']=' + repr(value) + '\n'
                        + ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n")\n'
                        + 'sys.exit(rc)\n')
                    wrapper.chmod(0o755)
                elif case == 'upstream-source':
                    file = source / (policy + '.soma')
                    file.write_bytes(file.read_bytes() + b'\n(* unverified Source *)\n')
                    expected = 'Stale checked public type source'
                elif case.startswith('policy-'):
                    file = root / ('build/soma-' + policy + '.json')
                    receipt = json.loads(file.read_text())
                    if case == 'policy-proof':
                        name = next(iter(receipt['properties']))
                        receipt['properties'][name]['witness'] = '0' * 64
                        expected = 'Imported policy proof differs'
                    elif case == 'policy-inventory':
                        del receipt['properties'][next(iter(receipt['properties']))]
                        expected = 'Imported policy proof inventory differs'
                    else:
                        receipt['assumptions'].append('Unapproved.new_law')
                        expected = 'Unapproved imported policy assumptions'
                    file.write_text(json.dumps(receipt))
                elif case == 'prefix-source':
                    file = source / (module + '_aliases.definition')
                    file.write_bytes(file.read_bytes() + b'\n(* unverified alias Source *)\n')
                    expected = 'Stale checked publication Source'
                else:
                    file = output / (module + '_types.rendered')
                    file.write_bytes(file.read_bytes() + b'\ncorrupt artifact bytes\n')
                    expected = 'Checked publication product provenance differs'
                product = generation.MODULES[module][0]
                for name in (product + '.ml', product + '.mli'):
                    (output / name).write_bytes(b'previously checked product\n')
                before = hashes(output)
                receipts_before = hashes(root / 'build')
                generation.ROOT = root
                os.environ['SOMA'] = str(wrapper) if wrapper else actual_compiler
                try:
                    generation.generate(output, module)
                except RuntimeError as error:
                    assert expected in str(error), (module, case, error)
                else:
                    raise AssertionError((module, case, 'accepted unchecked record view'))
                assert hashes(output) == before, 'rejection changed previous products'
                assert hashes(root / 'build') == receipts_before, 'rejection changed previous receipts'
                print('PASS:', module, case, 'rejected; previous products/receipts unchanged', flush=True)


if __name__ == '__main__':
    main()
