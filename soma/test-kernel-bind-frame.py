#!/usr/bin/env python3
"""Actual Kernel bind extraction rejects missing/changed frames and untrusted evidence."""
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
    for case in ('missing', 'module', 'operator', 'source', 'output', 'program', 'layout', 'contract'):
        with tempfile.TemporaryDirectory(prefix='kykeon-bind-frame-gate-') as temporary:
            root = Path(temporary)
            source = root / 'soma'
            output = root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'kernel_public_bind_root'
            names = {name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                     for suffix in ('.soma', '.exp')}
            names.update(generation.FOREIGN_SOURCES[module])
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            definition = source / (module + '.soma')
            text = definition.read_text()
            wrapper = None
            if case == 'missing':
                definition.write_text(text[:text.index('OCaml Native Publication Frame')])
                expected = 'Missing checked Kernel bind publication frame'
            elif case == 'module':
                definition.write_text(text.replace('As "Checked_kernel_public_bind_root"', 'As "Different"'))
                expected = 'Unexpected checked Kernel bind frame exports'
            elif case == 'operator':
                definition.write_text(text.replace('Operator "let*"', 'Operator "let+"'))
                expected = 'Unexpected checked Kernel bind frame exports'
            else:
                expected = {'source': 'Source assembly provenance differs',
                    'output': 'Source assembly output differs', 'program': 'Source assembly input differs',
                    'layout': 'Source assembly layout differs', 'contract': 'Source assembly owner contract differs'}[case]
                index = {'source': 2, 'output': 4, 'program': 5, 'layout': 8, 'contract': 9}[case]
                # Test-only metadata corruption after actual compilation;
                # this shim creates no OCaml source or runtime logic.
                wrapper = root / 'compiler'
                wrapper.write_text('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                    + 'args=sys.argv[1:]\nrc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                    + 'if rc==0 and args and args[0]=="extract":\n'
                    + ' p=Path(args[args.index("-o")+1])/"native_assemblies.manifest"\n'
                    + ' lines=p.read_text().splitlines();row=shlex.split(lines[1]);row[' + str(index) + ']="0"*64\n'
                    + ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n"+"\\n".join(lines[2:])+"\\n")\n'
                    + 'sys.exit(rc)\n')
                wrapper.chmod(0o755)
            for name in (module + '.rendered', 'uint63.ml', 'soma_nat.ml'):
                (output / name).write_bytes(b'previous checked product\n')
            before = hashes(output)
            generation.ROOT = root
            os.environ['SOMA'] = str(wrapper) if wrapper else actual_compiler
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted an incomplete/unauthenticated bind frame')
            assert hashes(output) == before, 'rejection changed prior products'
            assert not (root / ('build/soma-' + module + '.json')).exists(), 'rejection published a receipt'
            print('PASS:', case, 'rejected; prior products unchanged/no receipt', flush=True)


if __name__ == '__main__':
    main()
