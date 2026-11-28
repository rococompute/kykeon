"""Regression harness for the real native graph; never generates production code."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import shlex
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]


class NativeProject:
    def __init__(self, *outputs):
        self.temporary = tempfile.TemporaryDirectory(prefix='kykeon-native-publication-')
        self.root = Path(self.temporary.name)
        self.source = self.root / 'soma'
        self.source.mkdir()
        for path in (ROOT / 'soma').iterdir():
            if path.is_file() and path.suffix in {'.soma', '.exp', '.ext', '.definition', '.toml', '.c', '.h'}:
                shutil.copyfile(path, self.source / path.name)
        config = Path(os.environ.get('KYKEON_BUILD_CONFIG', ROOT / 'kykeon.build.toml')).read_text()
        plan = tomllib.loads(config)['build']
        nodes = {**plan.get('publish', {}), **plan.get('unit', {})}
        self.targets = [next(name for name, unit in nodes.items() if unit['output'] == output)
                        for output in outputs]
        self.products = self.root / 'products'
        self.project = self.root / 'project.toml'
        self.reference_products = ROOT / plan['directory']
        self.project.write_text(config.replace('directory = "' + plan['directory'] + '"',
                                               'directory = "products"', 1))
        configured = os.environ.get('SOMA', str(ROOT.parent / 'soma/_build/install/default/bin/soma'))
        self.compiler = shutil.which(configured) or configured
        self.outputs = outputs

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.temporary.cleanup()

    def run(self, action, error=None):
        args = [self.compiler, 'project', action, '--config', str(self.project)]
        for target in self.targets:
            args += ['--target', target]
        result = subprocess.run(args, capture_output=True, text=True)
        detail = result.stdout + result.stderr
        if error is None:
            assert result.returncode == 0, detail
        else:
            assert result.returncode != 0 and error in detail, detail
        assert not list((self.products / '.extract').glob('*.stage')), 'leaked extraction staging'
        return result

    def baseline(self):
        self.run('build')
        self.expected = {self.products / output: (self.reference_products / output).read_bytes()
                         for output in self.outputs}
        self.assert_unchanged()
        self.expected.update({path: path.read_bytes() for target in self.targets
                              for path in [self.products / '.receipts' / (target + '.toml')]})
        self.run('audit')
        self.assert_unchanged()

    def assert_unchanged(self):
        assert all(path.read_bytes() == data for path, data in self.expected.items()), \
            'changed final output or receipt'

    def native(self, producer):
        return self.products / '.extract' / ('extract_' + producer)

    def rejects_stale(self, path):
        original = path.read_bytes()
        changed = original + b'\n(* changed after checking *)\n'
        path.write_bytes(changed)
        try:
            self.run('audit', 'differs from fresh checking')
            assert path.read_bytes() == changed, 'audit repaired changed data'
            assert all(p == path or p.read_bytes() == data for p, data in self.expected.items())
        finally:
            path.write_bytes(original)
        self.assert_unchanged()

    def rebuild_corrupt_cache(self, producer, path, changed, rehash=False):
        """A build rechecks Source, rather than trusting even self-rehashed cache data."""
        directory = self.native(producer)
        inventory = directory / '.soma-ocaml-files'
        original, indexed = path.read_bytes(), inventory.read_bytes()
        path.write_bytes(changed)
        if rehash:
            rows = indexed.decode().splitlines()
            rows = [path.name + ' ' + hashlib.sha256(changed).hexdigest()
                    if row.split(' ')[0] == path.name else row for row in rows]
            inventory.write_text('\n'.join(rows) + '\n')
        self.run('build')
        assert path.read_bytes() == original and inventory.read_bytes() == indexed, \
            'native build reused corrupt prior extraction'
        self.assert_unchanged()

    def source_edit(self, path, changed, error, extracted):
        original = path.read_text()
        assert changed != original, 'source mutation did nothing'
        path.write_text(changed)
        try:
            result = self.run('build', error)
            assert 'OCaml: extracted ' + extracted + '.soma' in result.stdout, result.stdout + result.stderr
            self.assert_unchanged()
        finally:
            path.write_text(original)

    def manifest_edit(self, producer, manifest, index, value='0' * 64):
        path = self.native(producer) / manifest
        lines = path.read_text().splitlines()
        row = shlex.split(lines[1])
        row[index] = value
        lines[1] = ' '.join(map(json.dumps, row))
        self.rebuild_corrupt_cache(producer, path, ('\n'.join(lines) + '\n').encode(), rehash=True)
