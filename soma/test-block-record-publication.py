#!/usr/bin/env python3
"""Native block publication binds its canonical record and fresh upstream policy."""
import os
from pathlib import Path
import shlex
import tomllib

from native_project_test import NativeProject, ROOT


config = tomllib.loads(Path(os.environ.get('KYKEON_BUILD_CONFIG', ROOT / 'kykeon.build.toml')).read_text())['build']
prefix = next(unit['output'] for name, unit in config['unit'].items()
              if name.startswith('product_blk_public_types_') and '_rendered_' in name)
for module in ['blk_public', 'blk_public_types']:
    outputs = ['blk.ml', 'blk.mli', 'blk_policy.mli'] if module == 'blk_public' else [prefix, 'blk_policy.mli']
    with NativeProject(*outputs) as project:
        project.baseline()
        for case, path in [('upstream-source', project.source / 'blk_policy.soma'),
                           ('upstream-interface', project.products / 'blk_policy.mli')]:
            project.rejects_stale(path)
            print('PASS:', module, case, 'fresh audit rejects changed policy source/interface without repair', flush=True)
        if module == 'blk_public_types':
            definition = project.source / 'blk_public_types_primitives.definition'
            original = definition.read_text()
            for case in ['missing-record', 'wrong-name']:
                changed = (original.replace('OCaml Native Reexport Record t := blk_policy_native.device As "t".',
                                            'OCaml Native External Value t : unit -> unit := "Stdlib.ignore".')
                           if case == 'missing-record' else original.replace('As "t".', 'As "other".'))
                error = ('native_source_type_reexports.manifest' if case == 'missing-record'
                         else 'export contract differs')
                project.source_edit(definition, changed, error, 'blk_public_types')
                print('PASS:', module, case, 'native namespace contract retains the complete canonical record API', flush=True)
            continue
        project.manifest_edit('blk_policy', 'native_owned.manifest', 4)
        print('PASS:', module, 'upstream-manifest; native build regenerates canonical owner metadata', flush=True)
        directory = project.native('blk_policy')
        row = shlex.split((directory / 'native_owned.manifest').read_text().splitlines()[1])
        path = directory / row[3]
        project.rebuild_corrupt_cache('blk_policy', path, path.read_bytes() + b'\ncorrupt schema\n', rehash=True)
        print('PASS:', module, 'upstream-schema; native build restores freshly compiled canonical schema', flush=True)
        project.rejects_stale(project.source / 'blk_public_types.soma')
        print('PASS:', module, 'publication-source; fresh audit binds record declaration Source', flush=True)
        directory = project.native('blk_public_types')
        row = shlex.split((directory / 'native_source_type_reexports.manifest').read_text().splitlines()[1])
        path = directory / row[4]
        project.rebuild_corrupt_cache('blk_public_types', path, path.read_bytes() + b'\ncorrupt publication\n', rehash=True)
        print('PASS:', module, 'publication-bytes; native build replaces stale record prefix', flush=True)
        for case, index, value in [('publication-manifest', 3, '0' * 64), ('publication-owner', 7, 'Other.t')]:
            project.manifest_edit('blk_public_types', 'native_source_type_reexports.manifest', index, value)
            print('PASS:', module, case, 'native build rechecks canonical record publication metadata', flush=True)
