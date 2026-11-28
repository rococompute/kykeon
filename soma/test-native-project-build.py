#!/usr/bin/env python3
"""Guest's production graph preserves its shipped bytes and native audit."""
import hashlib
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
target = next(name for name, unit in plan['unit'].items() if unit['output'] == 'guest.ml')
expected = (ROOT / 'unikernel/lx/guest.ml').read_bytes()
with tempfile.TemporaryDirectory(prefix='kykeon-native-project-test-') as temporary:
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
    output = root / 'products/guest.ml'
    assert output.read_bytes() == expected, 'native graph changed Guest unit bytes'
    receipt = root / 'products/.receipts' / (target + '.toml')
    before = hashlib.sha256(receipt.read_bytes()).hexdigest()
    subprocess.run([compiler, 'project', 'audit', *args], check=True)
    assert hashlib.sha256(receipt.read_bytes()).hexdigest() == before
    output.write_bytes(expected + b'\n(* altered after publication *)\n')
    altered = output.read_bytes()
    result = subprocess.run([compiler, 'project', 'audit', *args], text=True, capture_output=True)
    assert result.returncode != 0 and 'published product differs from fresh checking' in result.stderr
    assert output.read_bytes() == altered, 'audit repaired a corrupted product'
    assert not list((root / 'products/.extract').glob('*.stage'))
    print('PASS: native Guest bytes and audit; corruption rejected without modifying published files')
