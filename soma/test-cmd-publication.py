#!/usr/bin/env python3
"""Real native Cmd publication enforces its declared export contract."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
configured = os.environ.get('SOMA', str(ROOT.parent / 'soma/_build/install/default/bin/soma'))
compiler = shutil.which(configured) or configured
config = (ROOT / 'kykeon.build.toml').read_text()
plan = tomllib.loads(config)['build']
target = next(name for name, unit in plan['unit'].items() if unit['output'] == 'cmd.ml')

with tempfile.TemporaryDirectory(prefix='kykeon-native-cmd-') as temporary:
    root = Path(temporary)
    source = root / 'soma'
    source.mkdir()
    for path in (ROOT / 'soma').iterdir():
        if path.is_file() and path.suffix in {'.soma', '.exp', '.ext', '.definition', '.toml', '.c', '.h'}:
            shutil.copyfile(path, source / path.name)
    project = root / 'project.toml'
    project.write_text(config.replace('directory = "unikernel/lx"', 'directory = "products"', 1))
    args = ['--config', str(project), '--target', target]
    subprocess.run([compiler, 'project', 'build', *args], check=True)
    output = root / 'products/cmd.ml'
    expected = output.read_bytes()
    assert expected == (ROOT / 'unikernel/lx/cmd.ml').read_bytes()
    receipt = root / 'products/.receipts' / (target + '.toml')
    before_receipt = receipt.read_bytes()
    subprocess.run([compiler, 'project', 'audit', *args], check=True)
    definition = source / 'cmd_publication.definition'
    main = source / 'cmd_public_facade.soma'
    original_definition, original_main = definition.read_text(), main.read_text()
    for case in ('types', 'values', 'projection'):
        if case == 'types':
            text = original_definition.replace('As "arg" From', 'As "argument" From')
        elif case == 'values':
            text = original_definition.replace('Reexport Binding lines :=', 'Reexport Binding line_list :=')
            main.write_text(original_main.replace('public_arg,lines,', 'public_arg,line_list,'))
        else:
            text = original_definition.replace('As "(_, getopt)"', 'As "(_, parser)"')
        assert text != original_definition, case
        definition.write_text(text)
        result = subprocess.run([compiler, 'project', 'build', *args], text=True, capture_output=True)
        assert 'OCaml: extracted cmd_public_facade.soma' in result.stdout, result.stdout + result.stderr
        assert result.returncode != 0 and 'export contract differs' in result.stderr, result.stdout + result.stderr
        assert output.read_bytes() == expected and receipt.read_bytes() == before_receipt
        assert not list((root / 'products/.extract').glob('*.stage'))
        definition.write_text(original_definition)
        main.write_text(original_main)
        print('PASS:', case, 'native export contract rejects incompatible Cmd publication; prior unit/receipt unchanged')
