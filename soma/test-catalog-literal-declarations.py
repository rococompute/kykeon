#!/usr/bin/env python3
"""Actual native publication rejects missing catalog declarations without repair.

Metadata corruption and declaration semantics are covered by the read-only
catalog regression. This exercises the real build boundary, without the
retired Python generator's publication tables or wrapper compiler.
"""
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
configured = os.environ.get('SOMA', str(ROOT.parent / 'soma/_build/install/default/bin/soma'))
compiler = shutil.which(configured) or configured
config = (ROOT / 'kykeon.build.toml').read_text()
plan = tomllib.loads(config)['build']
metadata = ROOT / 'unikernel/lx/.extract/extract_shell_catalog/native_literal_declarations.manifest'
artifact = next(row[5] for line in metadata.read_text().splitlines()[1:]
                if (row := shlex.split(line))[4] == 'shell_builtins')
target, node = next((name, value) for name, value in plan['publish'].items()
                    if value['extract'] == 'extract_shell_catalog' and value['file'] == artifact)

for case in ('missing', 'inventory'):
    with tempfile.TemporaryDirectory(prefix='kykeon-native-catalog-') as temporary:
        root = Path(temporary)
        source = root / 'soma'
        source.mkdir()
        for suffix in ('.soma', '.exp'):
            shutil.copyfile(ROOT / 'soma' / ('shell_catalog' + suffix), source / ('shell_catalog' + suffix))
        file = source / 'shell_catalog.soma'
        file.write_text('\n'.join(line for line in file.read_text().splitlines() if not (
            line.startswith('OCaml Native Literal Declaration') and
            (case == 'missing' or 'From shell_builtins.' in line))) + '\n')
        project = root / 'project.toml'
        project.write_text(config.replace('directory = "unikernel/lx"', 'directory = "products"', 1))
        output = root / 'products' / node['output']
        output.parent.mkdir(parents=True)
        previous = b'previous checked whole declaration\n'
        output.write_bytes(previous)
        result = subprocess.run([compiler, 'project', 'build', '--config', str(project), '--target', target],
                                text=True, capture_output=True)
        assert 'OCaml: extracted shell_catalog.soma' in result.stdout, result.stdout + result.stderr
        assert result.returncode != 0 and artifact in result.stderr, result.stdout + result.stderr
        assert output.read_bytes() == previous, 'failed publication changed its prior output'
        assert not (root / 'products/.receipts' / (target + '.toml')).exists()
        assert not list((root / 'products/.extract').glob('*.stage'))
        print('PASS:', case, 'native publication rejects absent whole declaration; prior output unchanged')
