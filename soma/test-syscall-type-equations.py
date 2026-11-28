#!/usr/bin/env python3
"""Native syscall ABI contracts pin type equations and freshly checked producer inputs."""
import re

from native_project_test import NativeProject


with NativeProject('kernel_syscall_dispatch.ml', 'kernel_syscall_dispatch.mli', 'kernel_syscall.mli') as project:
    project.baseline()
    definition = project.source / 'kernel_syscall_dispatch.soma'
    original = definition.read_text()
    for case in ['missing', 'wrong-target']:
        changed = (re.sub(r'^OCaml Native Type Equation[^\n]*\n', '', original, flags=re.M)
                   if case == 'missing' else original.replace('As "Kernel_syscall.syscall_kind".',
                                                             'As "Other.syscall_kind".'))
        project.source_edit(definition, changed, 'native ABI contract', 'kernel_syscall_dispatch')
        print('PASS:', case, 'native contract rejects absent/changed type equation before publication', flush=True)
    for case, path in [('upstream-source', project.source / 'kernel_syscall.soma'),
                       ('upstream-interface', project.products / 'kernel_syscall.mli')]:
        project.rejects_stale(path)
        print('PASS:', case, 'fresh native audit rejects changed policy input/output without repair', flush=True)
    for case, index in [('product-digest', 7), ('abi-digest', 9)]:
        project.manifest_edit('kernel_syscall_dispatch', 'native_type_equations.manifest', index)
        print('PASS:', case, 'native build regenerates checked type-equation metadata', flush=True)
