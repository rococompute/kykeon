#!/usr/bin/env python3
"""Real Glob extraction must reject broken publication dependencies atomically."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shlex
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    os.environ['SOMA'] = generation.compiler()
    producer = 'glob_public_types'
    actual_receipt = json.loads((ROOT / ('build/soma-' + producer + '.json')).read_text())
    cases = {
        'source': 'Stale checked publication Source',
        'properties': 'Unexpected checked Glob alias proof inventory',
        'assumptions': 'Unexpected checked Glob alias proof inventory',
        'source_inventory': 'Unexpected checked Glob alias proof inventory',
        'artifact': 'Checked publication product provenance differs',
        'rehashed_artifact': 'Checked native publication artifact differs',
        'label': 'Unexpected checked native publication scope',
        'order': 'Unexpected checked native publication scope',
        'manifest_source': 'Checked publication Source provenance differs',
        'target': 'Unexpected checked Glob policy alias target',
        'producer_target': 'Unexpected checked Glob policy alias target',
        'producer_proof': 'Soma policy proof audit failed',
    }
    for case, expected in cases.items():
        with tempfile.TemporaryDirectory(prefix='kykeon-glob-alias-gate-') as temporary:
            root = Path(temporary)
            source, output, build = root / 'soma', root / 'output', root / 'build'
            for directory in (source, output, build):
                directory.mkdir()
            for name in {m + suffix for m in ('glob_public', producer) for suffix in ('.soma', '.exp')} | set(generation.FOREIGN_SOURCES['glob_public']):
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            receipt = json.loads(json.dumps(actual_receipt))
            for name in receipt['products']:
                (output / name).write_bytes((ROOT / 'unikernel/lx' / name).read_bytes())
            metadata = output / (producer + '_native_module_aliases.manifest')
            header, line = metadata.read_text().splitlines()
            row = shlex.split(line)
            if case == 'source':
                path = source / 'glob_public_aliases.definition'
                path.write_bytes(path.read_bytes() + b'\n')
            elif case in ('properties', 'assumptions', 'source_inventory'):
                if case == 'properties': receipt['properties'] = {}
                elif case == 'assumptions': receipt['assumptions'] = ['unexpected']
                else: del receipt['source'][producer + '.exp']
            elif case in ('artifact', 'rehashed_artifact'):
                path = output / row[4]
                path.write_bytes(path.read_bytes() + b'\n')
                if case == 'rehashed_artifact': receipt['products'][path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
            elif case in ('label', 'order', 'manifest_source', 'target'):
                if case == 'label': row[0], row[6] = 'glob_public_aliases.Other', 'Other'
                elif case == 'order': row[8] = '1'
                elif case == 'manifest_source': row[3] = '0' * 64
                else: row[7] = 'Stdlib'
                metadata.write_text(header + '\n' + ' '.join(shlex.quote(v) for v in row) + '\n')
                receipt['products'][metadata.name] = hashlib.sha256(metadata.read_bytes()).hexdigest()
            elif case == 'producer_target':
                path = source / 'glob_public_aliases.definition'
                path.write_text(path.read_text().replace('"Shell_glob"', '"Stdlib"'))
            elif case == 'producer_proof':
                path = source / (producer + '.exp')
                path.write_text(path.read_text().replace('policy_alias_marker_is_canonical', 'renamed'))
            (build / ('soma-' + producer + '.json')).write_text(json.dumps(receipt))
            for name in ('glob.ml', 'glob.mli'):
                (output / name).write_bytes(b'previous checked product\n')
            before, before_receipts = hashes(output), hashes(build)
            generation.ROOT = root
            try:
                generation.generate(output, producer if case.startswith('producer_') else 'glob_public')
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted an incomplete/unauthenticated Glob alias')
            assert hashes(output) == before and hashes(build) == before_receipts, 'rejection changed prior products or receipts'
            print('PASS:', case, 'rejected; prior products and receipts unchanged', flush=True)


if __name__ == '__main__':
    main()
