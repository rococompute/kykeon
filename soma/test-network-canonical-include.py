#!/usr/bin/env python3
"""Native Net contracts retain the include; stale extraction metadata is never trusted."""
import re

from native_project_test import NativeProject


with NativeProject('net.ml', 'net.mli') as project:
    project.baseline()
    definition = project.source / 'net_state.soma'
    original = definition.read_text()
    changed = re.sub(r'^OCaml Native Canonical Include[^\n]*\n', '', original, flags=re.M)
    project.source_edit(definition, changed, 'native ABI contract', 'net_state')
    print('PASS: missing; native contract rejects a missing canonical include before publication', flush=True)
    for case, index in [('owner', 0), ('source', 2), ('schema', 6), ('implementation', 7),
                        ('interface', 8), ('identity', 9)]:
        project.manifest_edit('net_state', 'native_canonical_includes.manifest', index)
        print('PASS:', case, 'native build rechecks Source and regenerates include metadata', flush=True)
    path = project.native('net_state') / 'native_abi.manifest'
    changed = '\n'.join(line for line in path.read_text().splitlines()
                        if 'native-canonical-include-v1' not in line) + '\n'
    project.rebuild_corrupt_cache('net_state', path, changed.encode(), rehash=True)
    print('PASS: abi; native build does not reuse cached ABI evidence', flush=True)
