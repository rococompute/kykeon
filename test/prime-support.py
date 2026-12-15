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
from unittest.mock import patch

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

    def test_unverified_bytecode_is_excluded_from_the_archive(self):
        pack = module('prime_bytecode_overlay_test', HERE / 'scripts/pack-agent-root.py')
        compiler = self.root / 'mismatched-compiler'
        compiler.write_text('#!/bin/sh\nmkdir "$5" && touch "$5/partial.pyc"\nexit 1\n')
        compiler.chmod(0o755)
        with patch.object(pack, 'prime_compiler', return_value=str(compiler)):
            self.assertEqual(pack.prime_bytecode_layers(self.payload, '/opt/prime', self.root), [])
        self.assertFalse((self.root / 'bytecode').exists())
        self.assertIsNone(pack.prime_compiler(self.payload, '/opt/prime'))
        with patch.dict(os.environ, KYKEON_PRIME_BYTECODE='0'):
            self.assertIsNone(pack.prime_compiler(prime.DEFAULT_PAYLOAD, '/opt/prime'))

    def test_managed_bytecode_requires_opt_in(self):
        pack = module('prime_bytecode_opt_in', HERE / 'scripts/pack-agent-root.py')
        with patch.dict(os.environ), patch.object(pack.shutil, 'which', return_value='/test/python3.11'):
            os.environ.pop('KYKEON_PRIME_BYTECODE', None)
            self.assertIsNone(pack.prime_compiler(prime.DEFAULT_PAYLOAD.resolve(), '/opt/prime'))
            os.environ['KYKEON_PRIME_BYTECODE'] = '1'
            self.assertEqual(pack.prime_compiler(prime.DEFAULT_PAYLOAD.resolve(), '/opt/prime'), '/test/python3.11')
            self.assertIsNone(pack.prime_compiler(self.payload, '/opt/prime'))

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

    def test_elf_index_refreshes_after_payload_and_sysroot_changes(self):
        index = self.root / 'cache/elf-index.json'
        candidate = self.payload / 'optional-plugin'
        candidate.write_bytes(b'data')
        first = prime.dependencies(self.payload, self.runtime, elf_index=index)
        self.assertEqual(prime.dependencies(self.payload, self.runtime, elf_index=index), first)
        elf(candidate, needed=['libplugin.so'])
        with self.assertRaisesRegex(ValueError, 'missing ARM64 runtime libplugin.so'):
            prime.dependencies(self.payload, self.runtime, elf_index=index)
        lib = self.runtime / 'lib/libplugin.so'
        elf(lib)
        self.assertIn('/lib/libplugin.so', prime.dependencies(self.payload, self.runtime, elf_index=index))
        lib.unlink()
        with self.assertRaisesRegex(ValueError, 'missing ARM64 runtime libplugin.so'):
            prime.dependencies(self.payload, self.runtime, elf_index=index)

    def test_shared_scan_tracks_directory_aliases_without_probing_them_as_elfs(self):
        pack = module('pack_prime_tree', HERE / 'scripts/pack-agent-root.py')
        outside = self.root / 'external'
        external_elf = outside / 'external.so'
        elf(external_elf, needed=['libmissing.so'])
        (self.payload / 'linked-directory').symlink_to(outside, target_is_directory=True)
        (self.payload / 'alias').symlink_to('prime-agent')
        files = []
        before = pack.payload_digest(self.payload, '/opt/prime', files)
        guests = set(files)
        self.assertIn('/opt/prime/alias', guests)
        self.assertNotIn('/opt/prime/linked-directory/external.so', guests)
        kwargs = dict(elf_index=self.root / 'elf-index.json')
        resolved = prime.dependencies(self.payload, self.runtime, **kwargs,
                                      elf_inventory=(before.hexdigest(), files))
        self.assertEqual(resolved, {})
        self.assertEqual(pack.fingerprint(self.payload, '/opt/prime', [], before),
                         pack.fingerprint(self.payload, '/opt/prime', []))
        external_elf.write_bytes(b'changed contents')
        self.assertNotEqual(before.hexdigest(), pack.payload_digest(self.payload, '/opt/prime').hexdigest())
        cache = self.root / 'archive-cache'
        self.assertFalse(pack.clone_payload(cache, self.payload, '/opt/prime', [], None, before))
        self.assertFalse((cache / 'fingerprint').exists())

    def test_package_stamp_requires_same_payload_and_requirements(self):
        pack = module('prime_stamp_tree', HERE / 'scripts/pack-agent-root.py')
        index = self.root / 'cache/elf-index.json'

        def check():
            files = []
            signature = pack.payload_digest(self.payload, '/opt/prime', files).hexdigest()
            return prime.dependencies(self.payload, self.runtime, elf_index=index,
                                      elf_inventory=(signature, files))

        self.assertEqual(check(), {})
        with patch.object(prime, 'check_packages', side_effect=AssertionError('unexpected rescan')):
            self.assertEqual(check(), {})
        with patch.object(prime, 'requirements', return_value={'numpy': 'changed'}):
            with self.assertRaisesRegex(ValueError, 'needs numpy==changed'):
                check()
        site = self.payload / 'python/lib/python3.11/site-packages'
        next(site.glob('numpy-*.dist-info/METADATA')).unlink()
        with self.assertRaisesRegex(ValueError, 'needs numpy=='):
            check()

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
        for name in ('agent.sh', 'align-tar.py', 'toolchain.sh', 'guest-network.sh', 'mkrootfs.sh', 'archive-tree.py', 'pack-agent-root.py', 'prime-payload.py', 'prime-requirements.txt', 'linux_payload.py'):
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
        alias_name = 'python-alias-' + 'a' * 120
        (self.payload / alias_name).symlink_to('python/bin/python3.11')
        hardlink = self.payload / 'python independent copy'
        os.link(self.payload / 'python/bin/python3.11', hardlink)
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
            alias = tar.getmember(f'./opt/prime/{alias_name}')
            self.assertTrue(alias.isfile())
            for name in ('python independent copy', 'python/bin/python3.11'):
                self.assertTrue(tar.getmember(f'./opt/prime/{name}').isfile())
            self.assertEqual(tar.extractfile(alias).read(), (self.payload / 'python/bin/python3.11').read_bytes())
            config = json.load(tar.extractfile('./home/agent/.prime/agent/models.json'))
            token = config['providers']['xai']['apiKey']
            self.assertTrue(token.startswith('mat_'))
            self.assertEqual((repo / 'build/broker.tokens').read_text().split(), [token, 'xai'])
        self.assertNotIn(token, result.stdout + result.stderr)
        self.assertFalse(list(run.glob('stage.*')))

    @unittest.skipUnless(sys.platform == 'darwin', 'macOS payload clone')
    def test_cached_payload_refresh_and_private_layers(self):
        repo, env = self.launcher()
        source = self.payload / 'cache-probe'
        source.write_text('first')
        cached = repo / 'build/prime-archive/prefix.tar'

        def launch(name):
            run = repo / name
            subprocess.run([repo / 'scripts/agent.sh', 'prime', '--run-dir', run,
                            '--stdin-null', '--', '--version'], env=env,
                           capture_output=True, check=True)
            with tarfile.open(run / 'prime-run.tar') as tar:
                content = tar.extractfile('./opt/prime/cache-probe').read()
                config = json.load(tar.extractfile('./home/agent/.prime/agent/models.json'))
            return content, config['providers']['xai']['apiKey']

        first, token1 = launch('first')
        inode = cached.stat().st_ino
        second, token2 = launch('second')
        self.assertEqual((first, second), (b'first', b'first'))
        self.assertNotEqual(token1, token2)
        self.assertEqual(cached.stat().st_ino, inode)
        with tarfile.open(cached) as tar:
            self.assertFalse(any('/.prime/agent' in entry.name for entry in tar))
        source.write_text('other')
        self.assertEqual(launch('edited')[0], b'other')
        self.assertNotEqual(cached.stat().st_ino, inode)

    def test_project_overlay_replaces_prime_distribution_file(self):
        repo, env = self.launcher()
        overlay = self.root / 'project'
        entry = overlay / 'opt/prime/KYKEON-PAYLOAD.json'
        entry.parent.mkdir(parents=True)
        entry.write_bytes(b'project override')
        run = repo / 'run'
        result = subprocess.run(['sh', str(repo / 'scripts/agent.sh'), 'prime',
            '--run-dir', str(run), '--rootfs-dir', str(overlay), '--', '--version'],
            env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        with tarfile.open(run / 'prime-run.tar') as tar:
            self.assertEqual(tar.extractfile('./opt/prime/KYKEON-PAYLOAD.json').read(), entry.read_bytes())
        self.assertNotEqual((self.payload / 'KYKEON-PAYLOAD.json').read_bytes(), entry.read_bytes())

    def test_launcher_missing_payload_registers_no_token(self):
        repo, env = self.launcher()
        env['KYKEON_PRIME_PAYLOAD'] = str(self.root / 'missing')
        result = subprocess.run(['sh', str(repo / 'scripts/agent.sh'), 'prime', '--', '--version'],
                                env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((repo / 'build/broker.tokens').exists())


if __name__ == '__main__':
    unittest.main()
