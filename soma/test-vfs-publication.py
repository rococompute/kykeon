#!/usr/bin/env python3
"""Reject stale storage or incompatible typed VFS publications before writing."""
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
    for case in ('storage-source', 'storage-interface', 'values', 'record-order'):
        with tempfile.TemporaryDirectory(prefix='kykeon-vfs-publication-') as temporary:
            root = Path(temporary)
            source = root / 'soma'
            output = root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'vfs_public_facade'
            storage = json.loads((ROOT / 'build/soma-vfs_storage.json').read_text())
            names = set(storage['source'])
            names.update(name + suffix for name in [*generation.DEPENDENCIES[module], module]
                         for suffix in ('.soma', '.exp'))
            names.update(generation.FOREIGN_SOURCES[module])
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            (root / 'build/soma-vfs_storage.json').write_text(json.dumps(storage))
            (output / 'vfs_storage.mli').write_bytes((ROOT / 'unikernel/lx/vfs_storage.mli').read_bytes())
            definition = source / 'vfs_publication.definition'
            text = definition.read_text()
            if case == 'storage-source':
                with (source / 'vfs_storage.soma').open('a') as stream:
                    stream.write('\n(* not the authenticated storage Source *)\n')
                expected = 'Stale checked public type source'
            elif case == 'storage-interface':
                with (output / 'vfs_storage.mli').open('ab') as stream:
                    stream.write(b'(* unauthenticated storage interface *)\n')
                expected = 'Public type provenance differs'
            elif case == 'values':
                definition.write_text(text.replace('Reexport Binding entries :=', 'Reexport Binding directory_entries :='))
                main = source / 'vfs_public_facade.soma'
                main.write_text(main.read_text().replace(',entries).', ',directory_entries).'))
                expected = 'Unexpected checked VFS public declaration inventory'
            else:
                definition.write_text(text.replace('Vfs_root_runtime.next_ino; creation_native;', 'Vfs_root_runtime.creation_native; next_ino;'))
                expected = 'Unexpected checked VFS public declaration inventory'
            (output / 'vfs.ml').write_bytes(b'previously checked VFS facade\n')
            (output / 'uint63.ml').write_bytes(b'previously checked support\n')
            before = hashes(output)
            generation.ROOT = root
            os.environ.setdefault('SOMA', str(ROOT.parent / 'soma/_build/install/default/bin/soma'))
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted an unchecked publication')
            assert hashes(output) == before, 'publication changed previous products'
            assert not (root / 'build/soma-vfs_public_facade.json').exists()
            print('PASS:', case, 'rejected before publication; previous products unchanged', flush=True)


if __name__ == '__main__':
    main()
