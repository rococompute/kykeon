#!/usr/bin/env python3
"""Actual Net extraction rejects missing includes and unauthenticated evidence."""
import hashlib
import importlib.util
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
    cases = {
        'missing': (None, 'Missing checked Net canonical include'),
        'owner': (0, 'Unexpected checked Net canonical include owner'),
        'source': (2, 'Net canonical include Source differs'),
        'schema': (6, 'Net canonical include schema differs'),
        'implementation': (7, 'Net canonical include complete products differ'),
        'interface': (8, 'Net canonical include complete products differ'),
        'identity': (9, 'Net canonical include ABI identity differs'),
        'abi': (None, 'Net canonical include ABI identity differs'),
    }
    for case, (index, expected) in cases.items():
        with tempfile.TemporaryDirectory(prefix='kykeon-net-include-gate-') as temporary:
            root = Path(temporary)
            source, output = root / 'soma', root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'net_state'
            names = {name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                     for suffix in ('.soma', '.exp')}
            names.update(generation.FOREIGN_SOURCES[module])
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            wrapper = None
            if case == 'missing':
                definition = source / (module + '.soma')
                definition.write_text(definition.read_text().split('OCaml Native Canonical Include')[0])
            else:
                # Test-only metadata corruption following a real extraction.
                # This wrapper emits no OCaml source or runtime logic.
                wrapper = root / 'compiler'
                mutation = (' p=out/"native_abi.manifest"\n'
                            ' p.write_text("\\n".join(l for l in p.read_text().splitlines()'
                            ' if "native-canonical-include-v1" not in l)+"\\n")\n') if case == 'abi' else (
                            ' p=out/"native_canonical_includes.manifest"\n'
                            ' lines=p.read_text().splitlines();row=shlex.split(lines[1]);row[' + str(index) + ']="0"*64\n'
                            ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n")\n')
                wrapper.write_text('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                    + 'args=sys.argv[1:];rc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                    + 'if rc==0 and args and args[0]=="extract":\n'
                    + ' out=Path(args[args.index("-o")+1])\n' + mutation + 'sys.exit(rc)\n')
                wrapper.chmod(0o755)
            for name in ('net.ml', 'net.mli', 'net_native_canonical_includes.manifest', 'uint63.ml'):
                (output / name).write_bytes(b'previous checked product\n')
            before = hashes(output)
            generation.ROOT = root
            os.environ['SOMA'] = str(wrapper) if wrapper else actual_compiler
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted an incomplete/unauthenticated Net include')
            assert hashes(output) == before, 'rejection changed prior products'
            assert not (root / 'build/soma-net_state.json').exists(), 'rejection published a receipt'
            print('PASS:', case, 'rejected; prior products unchanged/no receipt', flush=True)


if __name__ == '__main__':
    main()
