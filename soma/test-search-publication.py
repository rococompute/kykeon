#!/usr/bin/env python3
"""Reject stale rule provenance and incompatible typed Search publications."""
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
    for case in ('rule-source', 'rule-interface', 'types', 'members', 'module-owner'):
        with tempfile.TemporaryDirectory(prefix='kykeon-search-publication-') as temporary:
            root = Path(temporary)
            source = root / 'soma'
            output = root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'search_public_facade'
            receipt = json.loads((ROOT / 'build/soma-search_select.json').read_text())
            names = set(receipt['source'])
            names.update(name + suffix for name in [*generation.DEPENDENCIES[module], module]
                         for suffix in ('.soma', '.exp'))
            names.update(generation.FOREIGN_SOURCES[module])
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            (root / 'build/soma-search_select.json').write_text(json.dumps(receipt))
            (output / 'search_select.mli').write_bytes((ROOT / 'unikernel/lx/search_select.mli').read_bytes())
            definition = source / 'search_publication.definition'
            text = definition.read_text()
            if case == 'rule-source':
                with (source / 'search_select.soma').open('a') as stream:
                    stream.write('\n(* not the authenticated rule Source *)\n')
                expected = 'Stale checked public type source'
            elif case == 'rule-interface':
                with (output / 'search_select.mli').open('ab') as stream:
                    stream.write(b'(* unauthenticated rule interface *)\n')
                expected = 'Public type provenance differs'
            else:
                before, after = {
                    'types': ('As "matcher".', 'As "match_state".'),
                    'members': ('((build, (word_ok,', '((compile, (word_ok,'),
                    'module-owner': ('Alias W := "Search_walk".', 'Alias W := "Search_walk_runtime".'),
                }[case]
                assert before in text
                definition.write_text(text.replace(before, after))
                expected = 'Unexpected checked Search public declaration inventory'
            (output / 'search.ml').write_bytes(b'previously checked Search facade\n')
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
            assert not (root / 'build/soma-search_public_facade.json').exists()
            print('PASS:', case, 'rejected before publication; previous products unchanged', flush=True)


if __name__ == '__main__':
    main()
