#!/usr/bin/env python3
"""Native record APIs retain their complete fields and freshly checked policy inputs."""
import re

from native_project_test import NativeProject


for module, output, policy, first in [('mem_public', 'mem', 'allocator_policy', 'page'),
                                       ('stubs_public', 'stubs', 'stubs_policy', 'native')]:
    with NativeProject(output + '.ml', output + '.mli', policy + '.mli') as project:
        project.baseline()
        definition = project.source / (module + '.soma')
        original = definition.read_text()
        for case in ['missing', 'missing-field']:
            changed = (re.sub(r'OCaml Native Public Record.*?\]\.', '', original, count=1, flags=re.S)
                       if case == 'missing' else original.replace('Field "' + first + '" := api_' + first + ';', ''))
            project.source_edit(definition, changed, 'native ABI contract', module)
            print('PASS:', module, case, 'native contract rejects incomplete public record fields', flush=True)
        project.rejects_stale(project.products / (policy + '.mli'))
        print('PASS:', module, 'upstream-interface; fresh audit rejects altered policy interface without repair', flush=True)
        project.manifest_edit(module, 'native_assemblies.manifest', 4)
        print('PASS:', module, 'assembly-digest; native build replaces stale assembly metadata', flush=True)
