#!/usr/bin/env python3
"""Real extraction cannot publish products that lose whole-artifact provenance."""
import hashlib
import importlib.util
import os
from pathlib import Path
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    os.environ['SOMA'] = generation.compiler()
    actual_read = generation.artifact_origin.CompilerProducts.read
    for case in ['plain_bytes', 'whole_slice', 'no_op_reformat', 'python_comment']:
        with tempfile.TemporaryDirectory(prefix='kykeon-publication-origin-gate-') as temporary:
            root = Path(temporary)
            source, output, build = root / 'soma', root / 'output', root / 'build'
            for directory in (source, output, build):
                directory.mkdir()
            for suffix in ('.soma', '.exp'):
                name = 'shell_catalog' + suffix
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            for name in ['shell_catalog.ml', 'shell_catalog.mli', 'uint63.ml']:
                (output / name).write_bytes(b'previous checked product\n')
            before = hashes(output)

            def changed_read(context, path):
                data = actual_read(context, path)
                if Path(path).name != 'prog.ml':
                    return data
                if case == 'plain_bytes':
                    return bytes(data)
                if case == 'whole_slice':
                    return data[:]
                if case == 'no_op_reformat':
                    return data.replace(b'not present in compiler output', b'changed')
                return data + b'(* Python comment *)\n'

            generation.ROOT = root
            with patch.object(generation.artifact_origin.CompilerProducts, 'read', changed_read):
                try:
                    generation.generate(output, 'shell_catalog')
                except ValueError as error:
                    assert ('not a whole compiler artifact composition' in str(error) or
                            'Python content cannot be inserted' in str(error)), (case, error)
                else:
                    raise AssertionError(case + ' published without whole-artifact provenance')
            assert hashes(output) == before and not list(build.iterdir()), 'rejection changed prior products or published a receipt'
            print('PASS:', case, 'rejected after real extraction; prior products unchanged/no receipt', flush=True)


if __name__ == '__main__':
    main()
