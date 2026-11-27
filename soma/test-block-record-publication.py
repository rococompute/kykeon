#!/usr/bin/env python3
"""Real extraction rejects unauthenticated block record views before publication."""
import hashlib
import importlib.util
import json
from pathlib import Path
import os
import shlex
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    actual_compiler = generation.compiler()
    cases = [('blk_public', case) for case in (
        'upstream-source', 'upstream-interface', 'upstream-manifest', 'upstream-schema',
        'publication-source', 'publication-bytes', 'publication-manifest', 'publication-owner')]
    cases += [('blk_public_types', case) for case in (
        'upstream-source', 'upstream-interface', 'missing-record', 'wrong-name')]
    for module, case in cases:
        with tempfile.TemporaryDirectory(prefix='kykeon-block-record-gate-') as temporary:
            root = Path(temporary)
            source = root / 'soma'
            output = root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            modules = ['blk_policy', 'blk_public_types'] if module == 'blk_public' else ['blk_policy']
            names = {name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                     for suffix in ('.soma', '.exp')}
            names.update(generation.FOREIGN_SOURCES.get(module, ()))
            for owner in modules:
                p = ROOT / ('build/soma-' + owner + '.json')
                receipt = json.loads(p.read_text())
                (root / 'build' / p.name).write_bytes(p.read_bytes())
                names.update(receipt['source'])
                for product in receipt['products']:
                    (output / product).write_bytes((ROOT / 'unikernel/lx' / product).read_bytes())
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            expected = 'Public type provenance differs'
            if case in ('upstream-source', 'publication-source'):
                file = source / ('blk_policy.soma' if case == 'upstream-source' else 'blk_public_types.soma')
                file.write_bytes(file.read_bytes() + b'\n(* unauthenticated Source *)\n')
                expected = 'Stale checked public type source'
            elif case in ('upstream-interface', 'upstream-manifest', 'publication-bytes', 'publication-manifest'):
                file = output / {'upstream-interface': 'blk_policy.mli',
                    'upstream-manifest': 'blk_policy_native_owned.manifest',
                    'publication-bytes': 'blk_public_types.rendered',
                    'publication-manifest': 'blk_public_types_native_source_type_reexports.manifest'}[case]
                file.write_bytes(file.read_bytes() + b'\ncorrupt bytes\n')
            elif case == 'upstream-schema':
                row = shlex.split((output / 'blk_policy_native_owned.manifest').read_text().splitlines()[1])
                file = output / row[3]
                file.write_bytes(file.read_bytes() + b'\n(* corrupt schema bytes *)\n')
            elif case == 'publication-owner':
                # Keep the individual manifest digest internally consistent;
                # the independent canonical-owner inventory must still reject it.
                file = output / 'blk_public_types_native_source_type_reexports.manifest'
                lines = file.read_text().splitlines()
                row = shlex.split(lines[1])
                row[7] = 'Other.t'
                file.write_text(lines[0] + '\n' + ' '.join(shlex.quote(v) for v in row) + '\n')
                receipt_file = root / 'build/soma-blk_public_types.json'
                receipt = json.loads(receipt_file.read_text())
                receipt['products'][file.name] = hashlib.sha256(file.read_bytes()).hexdigest()
                receipt_file.write_text(json.dumps(receipt))
                expected = 'Unexpected checked block record publication'
            else:
                file = source / 'blk_public_types_primitives.definition'
                text = file.read_text()
                if case == 'missing-record':
                    file.write_text(text.replace('OCaml Native Reexport Record t := blk_policy_native.device As "t".', 'OCaml Native External Value t : unit -> unit := "Stdlib.ignore".'))
                else:
                    file.write_text(text.replace('As "t".', 'As "other".'))
                expected = 'Missing checked public type declarations'
            for name in ('blk.ml', 'blk.mli', 'uint63.ml'):
                # Do not corrupt the shared runtime dependency used by receipts.
                if name != 'uint63.ml' or not (output / name).exists():
                    (output / name).write_bytes(b'previously checked product\n')
            before = hashes(output)
            receipts_before = hashes(root / 'build')
            generation.ROOT = root
            os.environ['SOMA'] = actual_compiler
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (module, case, error)
            else:
                raise AssertionError((module, case, 'accepted unchecked block publication'))
            assert hashes(output) == before, 'rejection changed previous products'
            assert hashes(root / 'build') == receipts_before, 'rejection changed receipts'
            print('PASS:', module, case, 'rejected; previous products and receipts unchanged', flush=True)


if __name__ == '__main__':
    main()
