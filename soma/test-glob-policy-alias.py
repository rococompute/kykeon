#!/usr/bin/env python3
"""Native Glob checks Source/proofs/API and never consumes prior cached publications."""
import re
import shlex

from native_project_test import NativeProject


with NativeProject('glob.ml', 'glob.mli') as project:
    project.baseline()
    producer = 'glob_public_types'
    definition = project.source / 'glob_public_aliases.definition'
    project.rejects_stale(definition)
    print('PASS: source; fresh audit rejects stale alias Source without repair', flush=True)
    for case in ['properties', 'assumptions', 'source_inventory', 'artifact', 'rehashed_artifact',
                 'label', 'order', 'manifest_source', 'target']:
        directory = project.native(producer)
        metadata = directory / 'native_module_aliases.manifest'
        lines = metadata.read_text().splitlines()
        row = shlex.split(lines[1])
        if case in {'properties', 'assumptions', 'source_inventory'}:
            path = directory / 'verification.toml'
            text = path.read_text()
            if case == 'properties':
                changed = re.sub(r'\[\[properties\]\].*?(?=\n\[|\Z)', '', text, flags=re.S)
            elif case == 'assumptions':
                changed = text.replace('used-assumptions = []', 'used-assumptions = ["unapproved"]')
            else:
                changed = re.sub(r'\[\[inputs\]\].*?(?=\n\[|\Z)', '', text, count=1, flags=re.S)
            assert changed != text, case
            changed = changed.encode()
        elif case in {'artifact', 'rehashed_artifact'}:
            path = directory / row[4]
            changed = path.read_bytes() + b'\ncorrupt prior publication\n'
        else:
            path = metadata
            if case == 'label':
                row[0], row[6] = 'glob_public_aliases.Other', 'Other'
            elif case == 'order':
                row[8] = '1'
            elif case == 'manifest_source':
                row[3] = '0' * 64
            else:
                row[7] = 'Stdlib'
            changed = (lines[0] + '\n' + ' '.join('"' + value + '"' for value in row) + '\n').encode()
        project.rebuild_corrupt_cache(producer, path, changed,
                                      rehash=case not in {'artifact', 'properties', 'assumptions', 'source_inventory'})
        print('PASS:', case, 'native build replaces corrupt cached metadata/artifact with fresh checking', flush=True)
    for case in ['producer_target', 'producer_proof', 'producer_label']:
        path = project.source / ('glob_public_types.exp' if case == 'producer_proof'
                                 else 'glob_public_aliases.definition')
        original = path.read_text()
        if case == 'producer_target':
            changed, expected = original.replace('"Shell_glob"', '"Stdlib"'), 'export contract differs'
        elif case == 'producer_label':
            changed, expected = original.replace('Alias Policy :=', 'Alias Other :='), 'export contract differs'
            main = project.source / 'glob_public_types.soma'
            original_main = main.read_text()
            main.write_text(original_main.replace('main := Policy.', 'main := Other.'))
            proof = project.source / 'glob_public_types.exp'
            original_proof = proof.read_text()
            proof.write_text(original_proof.replace('Policy = tt.', 'Other = tt.'))
        else:
            changed, expected = original.replace('policy_alias_marker_is_canonical', 'renamed'), 'policy_alias_marker_is_canonical'
        assert changed != original, case
        path.write_text(changed)
        try:
            result = project.run('build', expected)
            if case != 'producer_proof':
                assert 'OCaml: extracted glob_public_types.soma' in result.stdout, result.stdout + result.stderr
            project.assert_unchanged()
        finally:
            path.write_text(original)
            if case == 'producer_label':
                main.write_text(original_main)
                proof.write_text(original_proof)
        print('PASS:', case, 'native source verification/API rejects incompatible publication atomically', flush=True)
