#!/usr/bin/env python3
"""Native record views preserve original policy evidence and authenticate alias APIs."""
import re
import shlex
import tomllib

from native_project_test import NativeProject


for module, output, policy, interface in [('mem_public', 'mem', 'allocator', 'allocator_policy'),
                                          ('stubs_public', 'stubs', 'stubs_policy', 'stubs_policy')]:
    with NativeProject(output + '.ml', output + '.mli', interface + '.mli') as project:
        project.baseline()
        definition = project.source / (module + '.soma')
        original = definition.read_text()
        changed = re.sub(r'^OCaml Native Record View[^\n]*\n', '', original, flags=re.M)
        project.source_edit(definition, changed, 'native ABI contract', module)
        print('PASS:', module, 'missing; native ABI contract retains the checked record view', flush=True)
        for case, index, value in [('wrong-target', 5, 'Other.record'), ('product-digest', 7, '0' * 64),
                                    ('abi-digest', 9, '0' * 64)]:
            project.manifest_edit(module, 'native_record_views.manifest', index, value)
            print('PASS:', module, case, 'native build rechecks record view metadata instead of trusting cache', flush=True)
        project.rejects_stale(project.source / (policy + '.soma'))
        print('PASS:', module, 'upstream-source; fresh audit rejects changed policy input without repair', flush=True)
        for case in ['policy-proof', 'policy-inventory', 'policy-assumptions']:
            path = project.native(policy) / 'verification.toml'
            original_receipt = path.read_text()
            checked = tomllib.loads(original_receipt)
            if case == 'policy-proof':
                witness = checked['properties'][0]['witness']
                changed = original_receipt.replace('witness = "' + witness + '"', 'witness = "' + '0' * 64 + '"', 1)
            elif case == 'policy-inventory':
                changed = re.sub(r'\[\[properties\]\].*?(?=\n\[|\Z)', '', original_receipt, count=1, flags=re.S)
            else:
                changed = re.sub(r'^used-assumptions = .*$', 'used-assumptions = ["Unapproved.new_law"]',
                                 original_receipt, count=1, flags=re.M)
            assert changed != original_receipt, case
            project.rebuild_corrupt_cache(policy, path, changed.encode())
            print('PASS:', module, case, 'native build restores original checked policy evidence from Source', flush=True)
        project.rejects_stale(project.source / (module + '_aliases.definition'))
        print('PASS:', module, 'prefix-source; fresh audit binds imported alias Source', flush=True)
        directory = project.native(module + '_types')
        row = shlex.split((directory / 'native_module_aliases.manifest').read_text().splitlines()[1])
        path = directory / row[4]
        project.rebuild_corrupt_cache(module + '_types', path, path.read_bytes() + b'\ncorrupt aliases\n', rehash=True)
        print('PASS:', module, 'prefix-bytes; native build replaces corrupt prefix artifact', flush=True)
