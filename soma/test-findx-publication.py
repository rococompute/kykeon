#!/usr/bin/env python3
"""Exercise complete-artifact provenance gates through actual Findx extraction."""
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
    for case in ('source', 'tail'):
        with tempfile.TemporaryDirectory(prefix='kykeon-findx-publication-') as temporary:
            root = Path(temporary)
            source = root / 'soma'
            output = root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'findx_root_runtime'
            receipt_name = 'soma-findx_public_types.json'
            receipt = json.loads((ROOT / 'build' / receipt_name).read_text())
            names = set(receipt['source'])
            names.update(name + suffix for name in [*generation.DEPENDENCIES[module], module]
                         for suffix in ('.soma', '.exp'))
            names.update(generation.FOREIGN_SOURCES[module])
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            (root / 'build' / receipt_name).write_text(json.dumps(receipt))
            (output / 'findx_public_tail.rendered').write_bytes((ROOT / 'unikernel/lx/findx_public_tail.rendered').read_bytes())
            if case == 'source':
                with (source / 'findx_tail_publication.definition').open('a') as stream:
                    stream.write('\n(* not the authenticated Source *)\n')
                expected = 'Stale checked public type source'
            else:
                with (output / 'findx_public_tail.rendered').open('ab') as stream:
                    stream.write(b'(* unauthenticated bytes *)\n')
                expected = 'Public type provenance differs'
            (output / 'findx.ml').write_bytes(b'previously checked Findx facade\n')
            (output / 'uint63.ml').write_bytes(b'previously checked support\n')
            before = hashes(output)
            generation.ROOT = root
            os.environ.setdefault('SOMA', str(ROOT.parent / 'soma/_build/install/default/bin/soma'))
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted unauthenticated publication')
            assert hashes(output) == before, 'publication changed previous products'
            assert not (root / 'build/soma-findx_root_runtime.json').exists()
            print('PASS:', case, 'provenance rejected before publication; previous products unchanged', flush=True)


if __name__ == '__main__':
    main()
