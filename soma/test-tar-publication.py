#!/usr/bin/env python3
"""Real native Tar API contracts reject missing tuple exports and recheck caches."""
import json
import shlex

from native_project_test import NativeProject


with NativeProject('tar.ml', 'tar.mli') as project:
    project.baseline()
    definition = project.source / 'tar_public.soma'
    original = definition.read_text()
    for case in ['missing', 'missing-member']:
        if case == 'missing':
            changed = '\n'.join(line for line in original.splitlines()
                                if not line.startswith('OCaml Native Public Projection')) + '\n'
        else:
            changed = original.replace('(octal, cstr, pax)', '(octal, cstr, _)')
        assert changed != original, case
        definition.write_text(changed)
        try:
            result = project.run('build', 'native ABI contract')
            assert 'OCaml: extracted tar_public.soma' in result.stdout, result.stdout + result.stderr
            project.assert_unchanged()
        finally:
            definition.write_text(original)
        print('PASS:', case, 'native ABI contract rejects incomplete Tar API before publication', flush=True)
    for case, index in [('source', 2), ('output', 4), ('program', 5), ('layout', 8), ('contract', 9)]:
        path = project.native('tar_public') / 'native_assemblies.manifest'
        lines = path.read_text().splitlines()
        row = shlex.split(lines[1])
        row[index] = '0' * 64
        lines[1] = ' '.join(map(json.dumps, row))
        project.rebuild_corrupt_cache('tar_public', path, ('\n'.join(lines) + '\n').encode(), rehash=True)
        print('PASS:', case, 'native build regenerates checked assembly metadata; prior final units unchanged', flush=True)
