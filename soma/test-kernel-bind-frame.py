#!/usr/bin/env python3
"""Real native Kernel bind API contracts preserve the complete publication frame."""
import json
import shlex

from native_project_test import NativeProject


output = '.products/kernel_public_bind_root/product_kernel_public_bind_root_kernel_public_bind_root_rendered_ccfdc6cf.ml'
with NativeProject(output) as project:
    project.baseline()
    definition = project.source / 'kernel_public_bind_root.soma'
    original = definition.read_text()
    for case in ['missing', 'module', 'operator']:
        if case == 'missing':
            start = original.index('OCaml Native Publication Frame')
            end = original.index('Verification ', start)
            changed = original[:start] + original[end:]
        elif case == 'module':
            changed = original.replace('As "Checked_kernel_public_bind_root"', 'As "Different"')
        else:
            changed = original.replace('Operator "let*"', 'Operator "let+"')
        assert changed != original, case
        definition.write_text(changed)
        try:
            result = project.run('build', 'native ABI contract')
            assert 'OCaml: extracted kernel_public_bind_root.soma' in result.stdout, result.stdout + result.stderr
            project.assert_unchanged()
        finally:
            definition.write_text(original)
        print('PASS:', case, 'native ABI contract rejects a changed Kernel frame; prior product/receipt unchanged', flush=True)
    for case, index in [('source', 2), ('output', 4), ('program', 5), ('layout', 8), ('contract', 9)]:
        path = project.native('kernel_public_bind_root') / 'native_assemblies.manifest'
        lines = path.read_text().splitlines()
        row = shlex.split(lines[1])
        row[index] = '0' * 64
        lines[1] = ' '.join(map(json.dumps, row))
        project.rebuild_corrupt_cache('kernel_public_bind_root', path,
                                      ('\n'.join(lines) + '\n').encode(), rehash=True)
        print('PASS:', case, 'native build replaces corrupt cached metadata with a freshly checked frame', flush=True)
