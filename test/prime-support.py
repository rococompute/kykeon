#!/usr/bin/env python3
"""Offline Prime payload, ELF dependency and credential/launcher regressions."""
import importlib.util
import io
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / 'scripts'))

def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result

prime = module('prime_payload', HERE / 'scripts/prime-payload.py')
elf = module('elf_fixtures', HERE / 'test/pi-support.py').elf


class PrimeSupport(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='kykeon-prime-test-')
        self.root = Path(self.tmp.name)
        self.payload, self.runtime = self.root / 'payload', self.root / 'runtime'
        elf(self.payload / 'prime-agent')
        elf(self.payload / 'python/bin/python3.11')
        (self.payload / 'KYKEON-PAYLOAD.json').write_text(json.dumps({'version': prime.VERSION}))
        site = self.payload / 'python/lib/python3.11/site-packages'
        (site / 'rlm').mkdir(parents=True)
        (site / 'rlm/repl.py').write_text('# synthetic fixture\n')
        for name, version in prime.requirements().items():
            metadata = site / (name + '-' + version + '.dist-info')
            metadata.mkdir()
            (metadata / 'METADATA').write_text(f'Metadata-Version: 2.1\nName: {name}\nVersion: {version}\n')

    def tearDown(self):
        self.tmp.cleanup()

    def test_required_runtime_inventory(self):
        self.assertEqual(prime.dependencies(self.payload, self.runtime), {})
        site = self.payload / 'python/lib/python3.11/site-packages'
        next(site.glob('numpy-*.dist-info/METADATA')).unlink()
        with self.assertRaisesRegex(ValueError, 'needs numpy=='):
            prime.dependencies(self.payload, self.runtime)

    def test_missing_python_and_wrong_architecture(self):
        (self.payload / 'python/bin/python3.11').unlink()
        with self.assertRaisesRegex(ValueError, 'no Linux ARM64 python'):
            prime.dependencies(self.payload, self.runtime)
        elf(self.payload / 'python/bin/python3.11', machine=62)
        with self.assertRaisesRegex(ValueError, 'not a Linux ARM64'):
            prime.dependencies(self.payload, self.runtime)

    def test_origin_in_needed_path(self):
        elf(self.payload / 'python/bin/python3.11', needed=['$ORIGIN/../lib/libpython3.11.so.1.0'])
        elf(self.payload / 'python/lib/libpython3.11.so.1.0', needed=['libc.so.6'])
        elf(self.runtime / 'lib/aarch64-linux-gnu/libc.so.6')
        libs = prime.dependencies(self.payload, self.runtime)
        self.assertEqual(set(libs), {'/lib/aarch64-linux-gnu/libc.so.6'})

    def test_staging_credentials_and_provider_routes(self):
        for provider, (route, model, api) in prime.PROVIDERS.items():
            dest = self.root / provider
            prime.stage(self.payload, self.runtime, dest, 'http://broker.internal:18790/', 'mat_fixture', provider, '')
            path = dest / 'home/agent/.prime/agent/models.json'
            config = json.loads(path.read_text())['providers'][provider]
            self.assertEqual(config['baseUrl'], 'http://broker.internal:18790' + route)
            self.assertEqual(config['apiKey'], 'mat_fixture')
            self.assertEqual(config['api'], api)
            self.assertEqual(config['models'][0]['id'], model)
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertTrue((dest / 'opt/prime/python/bin/python3.11').is_file())

    def test_checksum_and_archive_paths(self):
        archive = self.root / 'bad.tar.gz'
        archive.write_bytes(b'wrong')
        with self.assertRaisesRegex(ValueError, 'checksum mismatch'):
            prime.verified_archive(archive, 'https://unused.invalid', prime.SHA256, archive)
        with tarfile.open(archive, 'w:gz') as tar:
            info = tarfile.TarInfo('../escape'); info.size = 1
            tar.addfile(info, io.BytesIO(b'x'))
        with self.assertRaisesRegex(ValueError, 'unsafe payload'):
            prime.extract(archive, self.root / 'extracted')
        self.assertFalse((self.root / 'escape').exists())

    def launcher(self):
        repo = self.root / 'kykeon'
        for name in ('scripts', 'broker', 'bin'):
            (repo / name).mkdir(parents=True)
        for name in ('agent.sh', 'toolchain.sh', 'mkrootfs.sh', 'prime-payload.py', 'prime-requirements.txt', 'linux_payload.py'):
            shutil.copy2(HERE / 'scripts' / name, repo / 'scripts' / name)
        for name, body in {
            'python3': f'#!/bin/sh\ncase "$1" in */ensure-running.py) exit 0;; esac\nexec "{sys.executable}" "$@"\n',
            'opam': '#!/bin/sh\ncase "$1" in switch) echo kykeon;; esac\n',
            'solo5-vmnet': f'#!{sys.executable}\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n# accepts --no-dns\n',
        }.items():
            (repo / 'bin' / name).write_text(body)
            (repo / 'bin' / name).chmod(0o755)
        headers = repo / 'switch/include/solo5'
        headers.mkdir(parents=True)
        (headers / 'solo5.h').write_text('#define SOLO5_HAVE_USER_MEMORY 1\n')
        env = {k:v for k,v in os.environ.items() if not k.startswith('KYKEON_PRIME_')}
        env.update(PATH=str(repo / 'bin') + os.pathsep + os.environ['PATH'],
                   OPAM_SWITCH_PREFIX=str(repo / 'switch'), KYKEON_SWITCH='kykeon',
                   KYKEON_PRIME_PAYLOAD=str(self.payload), KYKEON_PRIME_SYSROOT=str(self.runtime))
        return repo, env

    def test_launcher_capability_quoting_and_runtime(self):
        repo, env = self.launcher()
        prompt = "Synthetic 'quoted' text; $(do-not-execute)"
        run = repo / 'run'
        result = subprocess.run(['sh', str(repo / 'scripts/agent.sh'), 'prime', '--run-dir', str(run),
            '--stdin-null', '--', '--print', prompt], env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        args = json.loads(result.stdout)
        self.assertIn('--allow=192.168.105.1/32:18790', args)
        self.assertIn('--no-dns', args)
        self.assertIn('--env=PRIME_AGENT_KERNEL_PYTHON=/opt/prime/python/bin/python3.11', args)
        self.assertIn('--env=PI_OFFLINE=1', args)
        command = next(a[len('--cmd='):] for a in args if a.startswith('--cmd='))
        words = shlex.split(re.sub(r'\\(.)', r'\1', command))
        self.assertEqual(words[-2:], ['--print', prompt])
        self.assertIn('--no-session', words)
        with tarfile.open(run / 'prime-run.tar') as tar:
            config = json.load(tar.extractfile('./home/agent/.prime/agent/models.json'))
            token = config['providers']['xai']['apiKey']
            self.assertTrue(token.startswith('mat_'))
            self.assertEqual((repo / 'build/broker.tokens').read_text().split(), [token, 'xai'])
        self.assertNotIn(token, result.stdout + result.stderr)
        self.assertFalse(list(run.glob('stage.*')))

    def test_launcher_missing_payload_registers_no_token(self):
        repo, env = self.launcher()
        env['KYKEON_PRIME_PAYLOAD'] = str(self.root / 'missing')
        result = subprocess.run(['sh', str(repo / 'scripts/agent.sh'), 'prime', '--', '--version'],
                                env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((repo / 'build/broker.tokens').exists())


if __name__ == '__main__':
    unittest.main()
