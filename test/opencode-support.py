#!/usr/bin/env python3
"""Offline OpenCode payload, credential isolation and launcher checks."""
import hashlib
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

oc = module('opencode_payload', HERE / 'scripts/opencode-payload.py')
elf = module('pi_fixtures', HERE / 'test/pi-support.py').elf


class OpenCodeSupport(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='kykeon-opencode-test-')
        self.root = Path(self.tmp.name)
        self.payload, self.runtime = self.root / 'payload', self.root / 'runtime'
        elf(self.payload / 'opencode')
        (self.payload / 'KYKEON-PAYLOAD.json').write_text(json.dumps({'version': oc.VERSION}))

    def tearDown(self):
        self.tmp.cleanup()

    def test_provider_routes_and_capability_only(self):
        for provider, route in [('xai', '/xai/v1'), ('openai', '/openai/v1'), ('anthropic', '/anthropic')]:
            dest = self.root / provider
            with patch.dict(os.environ, {'XAI_API_KEY': 'HOST-SECRET-DO-NOT-COPY'}):
                oc.stage(self.payload, self.runtime, dest, 'http://broker.internal:18790/', 'mat_fixture', provider, 'custom-model')
            path = dest / 'home/agent/.config/opencode/opencode.json'
            data = json.loads(path.read_text())
            self.assertEqual(data['model'], provider + '/custom-model')
            self.assertEqual(data['provider'][provider]['options'], {'baseURL': 'http://broker.internal:18790' + route, 'apiKey': 'mat_fixture'})
            self.assertTrue(data['provider'][provider]['models']['custom-model']['tool_call'])
            self.assertFalse(data['snapshot'])
            self.assertFalse(data['lsp'])
            self.assertEqual(data['shell'], '/bin/sh')
            self.assertNotIn('HOST-SECRET', path.read_text())
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)

    def test_missing_runtime_before_staging(self):
        elf(self.payload / 'opencode', '/lib/ld-linux-aarch64.so.1')
        dest = self.root / 'guest'
        with self.assertRaisesRegex(ValueError, 'missing ARM64 runtime'):
            oc.stage(self.payload, self.runtime, dest, 'http://broker.internal', 'mat_fixture', 'xai', '')
        self.assertFalse(dest.exists())

    def test_wrong_architecture_or_release_rejected(self):
        elf(self.payload / 'opencode', machine=62)
        with self.assertRaisesRegex(ValueError, 'not a Linux ARM64'):
            oc.dependencies(self.payload, self.runtime)
        elf(self.payload / 'opencode')
        (self.payload / 'KYKEON-PAYLOAD.json').write_text('{"version":"wrong"}')
        with self.assertRaisesRegex(ValueError, 'pinned OpenCode'):
            oc.dependencies(self.payload, self.runtime)

    def archive(self, name='opencode'):
        path = self.root / 'release.tar.gz'
        with tarfile.open(path, 'w:gz') as tar:
            tar.add(self.payload / 'opencode', arcname=name)
        return path

    def test_fetch_hash_layout_and_existing_payload(self):
        archive = self.archive()
        dest = self.root / 'installed'
        with self.assertRaisesRegex(ValueError, 'checksum mismatch'):
            oc.fetch(archive, dest)
        self.assertFalse(dest.exists())
        with patch.object(oc, 'SHA256', hashlib.sha256(archive.read_bytes()).hexdigest()):
            oc.fetch(archive, dest)
            self.assertEqual(json.loads((dest / 'KYKEON-PAYLOAD.json').read_text())['version'], oc.VERSION)
            with self.assertRaisesRegex(ValueError, 'already exists'):
                oc.fetch(archive, dest)
        archive = self.archive('../escape')
        with patch.object(oc, 'SHA256', hashlib.sha256(archive.read_bytes()).hexdigest()):
            with self.assertRaisesRegex(ValueError, 'archive layout'):
                oc.fetch(archive, self.root / 'unsafe')
        self.assertFalse((self.root / 'escape').exists())

    def launcher(self):
        repo = self.root / 'kykeon'
        for name in ('scripts', 'broker', 'bin'):
            (repo / name).mkdir(parents=True)
        for name in ('agent.sh', 'align-tar.py', 'toolchain.sh', 'guest-network.sh', 'mkrootfs.sh', 'pack-agent-root.py', 'archive-tree.py', 'opencode-payload.py', 'linux_payload.py'):
            shutil.copy2(HERE / 'scripts' / name, repo / 'scripts' / name)
        stubs = {
            'python3': f'#!/bin/sh\ncase "$1" in */ensure-running.py) exit 0;; esac\nexec "{sys.executable}" "$@"\n',
            'opam': '#!/bin/sh\ncase "$1" in switch) echo kykeon;; esac\n',
            'solo5-vmnet': f'#!{sys.executable}\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n# accepts --no-dns\n',
        }
        for name, body in stubs.items():
            (repo / 'bin' / name).write_text(body)
            (repo / 'bin' / name).chmod(0o755)
        headers = repo / 'switch/include/solo5'
        headers.mkdir(parents=True)
        (headers / 'solo5.h').write_text('#define SOLO5_HAVE_USER_MEMORY 1\n')
        env = {k: v for k, v in os.environ.items() if not k.startswith('KYKEON_OPENCODE_')}
        env.update(PATH=str(repo / 'bin') + os.pathsep + os.environ['PATH'],
                   OPAM_SWITCH_PREFIX=str(repo / 'switch'), KYKEON_SWITCH='kykeon',
                   KYKEON_OPENCODE_PAYLOAD=str(self.payload), KYKEON_OPENCODE_SYSROOT=str(self.runtime))
        return repo, env

    def test_launcher_quoting_rootfs_and_egress(self):
        repo, env = self.launcher()
        prompt = "Write 'hello'; $(do-not-execute)"
        run = repo / 'run'
        result = subprocess.run(['sh', str(repo / 'scripts/agent.sh'), 'opencode', '--run-dir', str(run),
            '--stdin-null', '--console', 'screen', '--timeout', '45', '--', 'run', '--format', 'json', prompt],
            env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        args = json.loads(result.stdout)
        self.assertIn('--allow=192.168.105.1/32:18790', args)
        self.assertIn('--no-dns', args)
        self.assertIn('--stdin-null', args)
        self.assertIn('--env=OPENCODE_DISABLE_MODELS_FETCH=1', args)
        self.assertIn('--env=BUN_JSC_useConcurrentGC=false', args)
        self.assertIn('--env=BUN_JSC_useConcurrentJIT=false', args)
        self.assertIn('--env=BUN_JSC_thresholdForOptimizeAfterWarmUp=8000', args)
        command = next(a[len('--cmd='):] for a in args if a.startswith('--cmd='))
        self.assertEqual(shlex.split(re.sub(r'\\(.)', r'\1', command)),
                         ['/opt/opencode/opencode', '--pure', 'run', '--format', 'json', prompt])
        with tarfile.open(run / 'opencode-run.tar') as tar:
            config = json.load(tar.extractfile('./home/agent/.config/opencode/opencode.json'))
            token = config['provider']['xai']['options']['apiKey']
            self.assertTrue(token.startswith('mat_'))
            self.assertEqual((repo / 'build/broker.tokens').read_text().split(), [token, 'xai'])
        self.assertNotIn(token, result.stdout + result.stderr)
        self.assertFalse(list(run.glob('stage.*')))

    def test_launcher_engine_defaults_only_apply_to_run_and_allow_overrides(self):
        repo, env = self.launcher()
        launcher = ['sh', str(repo / 'scripts/agent.sh'), 'opencode', '--run-dir', str(repo / 'run')]
        for arguments, expected in (
                ([], []),
                (['--env', 'BUN_JSC_useConcurrentGC=true', '--env', 'BUN_JSC_thresholdForOptimizeAfterWarmUp=1000',
                  '--', 'run'],
                 ['--env=BUN_JSC_useConcurrentGC=true', '--env=BUN_JSC_useConcurrentJIT=false',
                  '--env=BUN_JSC_thresholdForOptimizeAfterWarmUp=1000'])):
            with self.subTest(arguments=arguments):
                result = subprocess.run(launcher + arguments, env=env, capture_output=True, text=True, check=True)
                options = [value for value in json.loads(result.stdout) if value.startswith('--env=BUN_JSC_')]
                self.assertCountEqual(options, expected)

    def test_launcher_missing_payload_does_not_register_token(self):
        repo, env = self.launcher()
        env['KYKEON_OPENCODE_PAYLOAD'] = str(self.root / 'missing')
        result = subprocess.run(['sh', str(repo / 'scripts/agent.sh'), 'opencode', '--', '--version'],
                                env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('no Linux ARM64 OpenCode', result.stderr)
        self.assertFalse((repo / 'build/broker.tokens').exists())


if __name__ == '__main__':
    unittest.main()
