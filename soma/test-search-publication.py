#!/usr/bin/env python3
"""Native Search contracts and fresh audit reject API drift and stale rules."""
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
targets = {file: next(name for name, unit in plan['unit'].items() if unit['output'] == file)
           for file in ('search.ml', 'search_select.mli')}

with tempfile.TemporaryDirectory(prefix='kykeon-native-search-') as temporary:
    root = Path(temporary)
    source = root / 'soma'
    source.mkdir()
    for path in (ROOT / 'soma').iterdir():
        if path.is_file() and path.suffix in {'.soma', '.exp', '.ext', '.definition', '.toml', '.c', '.h'}:
            shutil.copyfile(path, source / path.name)
    project = root / 'project.toml'
    project.write_text(config.replace('directory = "unikernel/lx"', 'directory = "products"', 1))
    args = ['--config', str(project)]
    for target in targets.values(): args += ['--target', target]
    subprocess.run([compiler, 'project', 'build', *args], check=True)
    expected = {file: (root / 'products' / file).read_bytes() for file in targets}
    assert all(data == (ROOT / 'unikernel/lx' / file).read_bytes() for file, data in expected.items())
    receipts = {root / 'products/.receipts' / (target + '.toml'): None for target in targets.values()}
    receipts = {file: file.read_bytes() for file in receipts}
    subprocess.run([compiler, 'project', 'audit', *args], check=True)
    for case in ('rule-source', 'rule-interface'):
        file = source / 'search_select.soma' if case == 'rule-source' else root / 'products/search_select.mli'
        original = file.read_bytes()
        changed = original + b'\n(* changed rule input or output *)\n'
        file.write_bytes(changed)
        result = subprocess.run([compiler, 'project', 'audit', *args], text=True, capture_output=True)
        assert result.returncode != 0 and 'differs from fresh checking' in result.stderr, result.stdout + result.stderr
        assert file.read_bytes() == changed, 'audit repaired changed data'
        assert all(file.read_bytes() == data for file, data in receipts.items())
        file.write_bytes(original)
        print('PASS:', case, 'native fresh audit rejects stale rule source/interface without repair')
    definition = source / 'search_publication.definition'
    original_definition = definition.read_text()
    for case, before, after in [
            ('types', 'As "matcher".', 'As "match_state".'),
            ('members', '((build, (word_ok,', '((compile, (word_ok,'),
            ('module-owner', 'Alias W := "Search_walk".', 'Alias W := "Search_walk_runtime".')]:
        assert before in original_definition, case
        definition.write_text(original_definition.replace(before, after))
        result = subprocess.run([compiler, 'project', 'build', '--config', str(project),
                                 '--target', targets['search.ml']], text=True, capture_output=True)
        assert 'OCaml: extracted search_public_facade.soma' in result.stdout, result.stdout + result.stderr
        assert result.returncode != 0 and 'export contract differs' in result.stderr, result.stdout + result.stderr
        assert (root / 'products/search.ml').read_bytes() == expected['search.ml']
        assert all(file.read_bytes() == data for file, data in receipts.items())
        definition.write_text(original_definition)
        print('PASS:', case, 'native export contract rejects incompatible Search publication; prior units/receipts unchanged')
    assert not list((root / 'products/.extract').glob('*.stage'))
