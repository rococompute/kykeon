#!/usr/bin/env python3
"""Reject actual catalog extraction with incomplete or corrupted publications."""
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
        'missing': (None, 'Missing checked catalog literal declarations'),
        'inventory': (None, 'Unexpected checked catalog declaration inventory'),
        'source': (2, 'Literal declaration Source differs'),
        'artifact': (6, 'Literal declaration artifact differs'),
        'signature': (7, 'Literal declaration artifact differs'),
        'program': (8, 'Literal declaration complete inputs differ'),
        'interface': (9, 'Literal declaration complete inputs differ'),
        'identity': (10, 'Literal declaration ABI identity differs'),
        'contract': (11, 'Literal declaration owner contract differs'),
        'abi': (None, 'Literal declaration ABI identity differs'),
    }
    for case, (index, expected) in cases.items():
        with tempfile.TemporaryDirectory(prefix='kykeon-catalog-publication-gate-') as temporary:
            root = Path(temporary)
            source, output = root / 'soma', root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'shell_catalog'
            for suffix in ('.soma', '.exp'):
                (source / (module + suffix)).write_bytes((ROOT / 'soma' / (module + suffix)).read_bytes())
            wrapper = None
            if case in ('missing', 'inventory'):
                path = source / (module + '.soma')
                lines = path.read_text().splitlines()
                path.write_text('\n'.join(line for line in lines if not (
                    line.startswith('OCaml Native Literal Declaration') and
                    (case == 'missing' or 'From shell_builtins.' in line))) + '\n')
            else:
                # Test-only evidence corruption after real compilation. This
                # wrapper creates no OCaml source or production runtime logic.
                wrapper = root / 'compiler'
                mutation = (' p=out/"native_abi.manifest"\n'
                            ' p.write_text("\\n".join(l for l in p.read_text().splitlines()'
                            ' if "native-literal-declaration-v1" not in l)+"\\n")\n') if case == 'abi' else (
                            ' p=out/"native_literal_declarations.manifest"\n'
                            ' lines=p.read_text().splitlines();row=shlex.split(lines[1]);row[' + str(index) + ']="0"*64\n'
                            ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n"+"\\n".join(lines[2:])+"\\n")\n')
                wrapper.write_text('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                    + 'args=sys.argv[1:];rc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                    + 'if rc==0 and args and args[0]=="extract":\n'
                    + ' out=Path(args[args.index("-o")+1])\n' + mutation + 'sys.exit(rc)\n')
                wrapper.chmod(0o755)
            for name in ('shell_catalog.ml', 'shell_catalog.mli', 'shell_catalog_native_literal_declarations.manifest'):
                (output / name).write_bytes(b'previous checked product\n')
            before = hashes(output)
            generation.ROOT = root
            os.environ['SOMA'] = str(wrapper) if wrapper else actual_compiler
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted an incomplete/unauthenticated catalog declaration')
            assert hashes(output) == before, 'rejection changed prior products'
            assert not (root / 'build/soma-shell_catalog.json').exists(), 'rejection published a receipt'
            print('PASS:', case, 'rejected; prior products unchanged/no receipt', flush=True)


if __name__ == '__main__':
    main()
