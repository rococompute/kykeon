#!/usr/bin/env python3
"""Real Guest/Findx graphs preserve their shipped bytes and reject stale publications."""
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
           for file in ('guest.ml', 'findx.ml')}
expected = {file: (ROOT / 'unikernel/lx' / file).read_bytes() for file in targets}
with tempfile.TemporaryDirectory(prefix='kykeon-native-project-test-') as temporary:
    root = Path(temporary)
    source = root / 'soma'
    source.mkdir()
    for path in (ROOT / 'soma').iterdir():
        if path.is_file() and path.suffix in {'.soma', '.exp', '.ext', '.definition', '.toml', '.c', '.h'}:
            shutil.copyfile(path, source / path.name)
    project = root / 'project.toml'
    project.write_text(config.replace('directory = "unikernel/lx"', 'directory = "products"', 1))
    args = ['--config', str(project)]
    for target in targets.values():
        args += ['--target', target]
    subprocess.run([compiler, 'project', 'build', *args], check=True)
    receipts = {}
    for file, target in targets.items():
        assert (root / 'products' / file).read_bytes() == expected[file], 'native graph changed ' + file
        receipt = root / 'products/.receipts' / (target + '.toml')
        receipts[receipt] = receipt.read_bytes()
    subprocess.run([compiler, 'project', 'audit', *args], check=True)
    assert all(path.read_bytes() == before for path, before in receipts.items())
    for file, target in targets.items():
        output = root / 'products' / file
        altered = expected[file] + b'\n(* altered after publication *)\n'
        output.write_bytes(altered)
        result = subprocess.run([compiler, 'project', 'audit', '--config', str(project), '--target', target],
                                text=True, capture_output=True)
        assert result.returncode != 0 and 'published product differs from fresh checking' in result.stderr, result.stderr
        assert output.read_bytes() == altered, 'audit repaired a corrupted product'
        output.write_bytes(expected[file])
    # The old Findx test rejected a stale, separately copied tail. The native
    # graph extracts it from source instead; a changed source must invalidate
    # the existing publication evidence even when its runtime bytes agree.
    upstream = source / 'findx_tail_publication.definition'
    upstream.write_bytes(upstream.read_bytes() + b'\n(* changed source input *)\n')
    result = subprocess.run([compiler, 'project', 'audit', '--config', str(project),
                             '--target', targets['findx.ml']], text=True, capture_output=True)
    assert result.returncode != 0 and 'differs from fresh checking' in result.stderr, result.stderr
    assert all(path.read_bytes() == before for path, before in receipts.items())
    assert all((root / 'products' / file).read_bytes() == data for file, data in expected.items())
    assert not list((root / 'products/.extract').glob('*.stage'))
    print('PASS: native Guest/Findx bytes and audit; changed products and upstream source rejected without repair')
