#!/usr/bin/env python3
"""Native Textutil publication checks source freshness, complete artifacts and API."""
import shlex

from native_project_test import NativeProject


with NativeProject('textutil.ml') as project:
    project.baseline()
    definition = project.source / 'textutil_publication.definition'
    project.rejects_stale(definition)
    print('PASS: source; fresh native audit rejects stale Source without repair', flush=True)
    producer = 'textutil_public_types'
    for case, manifest in [('values', 'value_reexports'), ('modules', 'module_aliases')]:
        directory = project.native(producer)
        row = shlex.split((directory / ('native_' + manifest + '.manifest')).read_text().splitlines()[1])
        path = directory / row[4]
        project.rebuild_corrupt_cache(producer, path, path.read_bytes() + b'\ncorrupt publication\n')
        print('PASS:', case, 'native build rechecks Source and replaces corrupt cached artifact', flush=True)
    original = definition.read_text()
    for case, before, after in [
            ('inventory', 'Module Alias P :=', 'Module Alias Different :='),
            ('target', 'Alias P := "Textutil_core".', 'Alias P := "Textutil_sort".')]:
        assert before in original
        definition.write_text(original.replace(before, after))
        try:
            result = project.run('build', 'export contract differs')
            assert 'OCaml: extracted textutil_public_types.soma' in result.stdout, result.stdout + result.stderr
            project.assert_unchanged()
        finally:
            definition.write_text(original)
        print('PASS:', case, 'native API contract rejects valid but incompatible Source', flush=True)
