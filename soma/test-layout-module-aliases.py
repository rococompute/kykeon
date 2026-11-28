#!/usr/bin/env python3
"""Native ABI contracts retain every canonical layout module; caches are disposable."""
import re
import shlex

from native_project_test import NativeProject


LAYOUTS = {
    'kernel_image_provider': ('kernel_image_storage_native.fimg', 'Layout'),
    'workspace_public_runtime': ('workspace_public_primitives.t', 'Layout'),
    'elf_layout': ('elf_layout_native.image', 'Layout'),
    'guest_layout': ('guest_layout_native.space', 'Layout'),
    'kernel_proc_layout': ('kernel_proc_layout_native.proc', 'Layout'),
    'shell_io': ('shell_io_native.channel', 'Layout'),
    'vfs_storage': ('vfs_storage_native.data', 'Storage'),
    'kernel_objects': ('kernel_objects_native.pipe', 'Layout'),
}
for module, (schema, label) in LAYOUTS.items():
    with NativeProject(module + '.ml', module + '.mli') as project:
        project.baseline()
        definition = project.source / (module + '.soma')
        original = definition.read_text()
        for case in ['missing', 'wrong-alias']:
            changed = (re.sub(r'OCaml Native Public Modules.*?\]\.', '', original, count=1, flags=re.S)
                       if case == 'missing' else original.replace('Module "' + label + '"', 'Module "Different"'))
            project.source_edit(definition, changed, 'native ABI contract', module)
            print('PASS:', module, case, 'native ABI contract rejects changed canonical module API', flush=True)
        directory = project.native(module)
        rows = [shlex.split(line) for name in ['native_owned.manifest', 'native_algebraic.manifest']
                if (directory / name).is_file() for line in (directory / name).read_text().splitlines()[1:]]
        schema_row = next(row for row in rows if row[0] == schema)
        artifact = directory / schema_row[3]
        project.rebuild_corrupt_cache(module, artifact, artifact.read_bytes() + b'\ncorrupt schema\n', rehash=True)
        print('PASS:', module, 'schema-bytes; native build replaces corrupt canonical artifact', flush=True)
        project.manifest_edit(module, 'native_assemblies.manifest', 4)
        print('PASS:', module, 'assembly-digest; native build regenerates complete metadata', flush=True)
