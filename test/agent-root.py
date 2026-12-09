#!/usr/bin/env python3
"""Compare the direct session tar to the merged archive and its fallback."""
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / 'scripts'
spec = importlib.util.spec_from_file_location('pack_agent', SCRIPTS / 'pack-agent-root.py')
pack = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pack)


def inventory(stream):
    with tarfile.open(fileobj=stream) as archive:
        return {entry.name: (entry.type, entry.mode, entry.uid, entry.gid,
                             archive.extractfile(entry).read() if entry.isfile() else None)
                for entry in archive}


class SessionArchive(unittest.TestCase):
    @unittest.skipUnless(sys.platform == 'darwin' and shutil.which('cc'), 'requires Darwin FTS and cc')
    def test_native_prime_scan_matches_ordered_metadata_and_falls_back(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp).resolve()
            tree = base / 'payload'
            child = tree / 'dir'
            child.mkdir(parents=True)
            data = child / 'file'
            data.write_bytes(b'one')
            (tree / 'dirlink').symlink_to('dir')
            (tree / 'filelink').symlink_to('dir/file')
            os.link(data, tree / 'hardlink')
            (tree / 'line\nfeed').touch()
            # Cross multiple frames before an unsupported entry aborts the walk.
            for i in range(750):
                (child / str(i)).touch()
            cache = base / 'cache'
            pack.prepare_prime_scanner(cache)
            scanner = cache / 'tree-scan-v1'
            self.assertTrue(scanner.is_file())

            def compare():
                initial = hashlib.sha256(b'seed')
                expected = initial.copy()
                names = []
                pack.hash_tree(expected, tree, '.', tree.stat(), set(), '/opt/prime', names)
                files = []
                got = pack.scan_prime_tree(scanner, tree, '/opt/prime', initial, files)
                self.assertEqual(got.digest(), expected.digest())
                self.assertEqual(files, names)
                self.assertEqual(initial.digest(), hashlib.sha256(b'seed').digest())
                return expected.digest()

            first = compare()
            data.write_bytes(b'changed')
            self.assertNotEqual(compare(), first)
            for name, target in [('zz-cycle', '.'), ('zz-dangling', 'absent'), ('zz-ü', 'dir')]:
                link = tree / name
                link.symlink_to(target)
                initial = hashlib.sha256(b'seed')
                files = ['existing']
                self.assertIsNone(pack.scan_prime_tree(scanner, tree, '/opt/prime', initial, files))
                self.assertEqual(files, ['existing'])
                self.assertEqual(initial.digest(), hashlib.sha256(b'seed').digest())
                link.unlink()
            with tempfile.NamedTemporaryFile(mode='w', dir=base, delete=False) as incomplete:
                incomplete.write("#!/bin/sh\nexit 0\n")
            os.chmod(incomplete.name, 0o700)
            self.assertIsNone(pack.scan_prime_tree(incomplete.name, tree, '/opt/prime', initial, files))
            self.assertEqual(files, ['existing'])

    def test_jj_config_and_editor_exist_only_for_an_installed_payload(self):
        with tempfile.TemporaryDirectory() as temp:
            stage = Path(temp)
            editor = stage / 'jj-bin/kykeon-no-editor'
            config = stage / 'home/agent/.config/jj/config.toml'
            with patch.object(pack, 'installed_jj', return_value=None):
                self.assertEqual(pack.stage_jj(stage), [])
            self.assertFalse(editor.exists())
            self.assertFalse(config.exists())
            binary = stage / 'installed-jj'
            with patch.object(pack, 'installed_jj', return_value=binary):
                self.assertEqual(pack.stage_jj(stage), [f'{binary}=/usr/bin/jj',
                                 f'{editor}=/usr/bin/kykeon-no-editor'])
            self.assertIn('editor = "kykeon-no-editor"', config.read_text())
            self.assertTrue(os.access(editor, os.X_OK))

    @unittest.skipUnless(sys.platform == 'darwin', 'requires APFS clone support')
    def test_runtime_library_cache_invalidation_and_private_config(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            scripts = root / 'scripts'
            scripts.symlink_to(SCRIPTS, target_is_directory=True)
            stage = root / 'stage'
            config = stage / 'home/agent/config'
            config.parent.mkdir(parents=True)
            payload = root / 'pi'
            payload.mkdir()
            (payload / 'pi').write_bytes(b'agent')
            library = root / 'runtime lib.so'
            library.write_bytes(b'first')
            manifest = stage / 'runtime.json'
            manifest.write_text(json.dumps([f'{library}=/lib/lib.so']))
            output = stage / 'rootfs.tar'
            args = ['pack-agent-root', str(output), '--runtime-libraries', str(manifest),
                    '--archive-tree', f'{payload}=/opt/pi', f'{stage}/home/agent=/home/agent']
            prefix = root / 'build/pi-archive/prefix.tar'
            with patch.object(pack, 'SCRIPTS', scripts), patch.object(sys, 'argv', args):
                for number, value in enumerate((b'first', b'first', b'later')):
                    if number == 2:
                        library.write_bytes(value)
                    config.write_text(f'session-{number}')
                    pack.main()
                    if number == 0:
                        inode = prefix.stat().st_ino
                    elif number == 1:
                        self.assertEqual(prefix.stat().st_ino, inode)
                    with tarfile.open(output) as archive:
                        self.assertEqual(archive.extractfile('./lib/lib.so').read(), value)
                        self.assertEqual(archive.extractfile('./home/agent/config').read(),
                                         f'session-{number}'.encode())
                    with tarfile.open(prefix) as archive:
                        self.assertNotIn('./home/agent/config', archive.getnames())
                    output.unlink()

    @unittest.skipUnless(sys.platform == 'darwin', 'requires Darwin hole punching')
    def test_sparse_archive_keeps_partial_blocks_and_cross_chunk_runs(self):
        with tempfile.TemporaryFile() as stream:
            block = os.fstatvfs(stream.fileno()).f_frsize
            for tail in (b'', b'end', bytes(17)):
                data = b'a' * block + bytes(300 * block) + tail
                stream.seek(0)
                stream.write(data)
                stream.truncate()
                pack.release_zero_blocks(stream)
                stream.seek(0)
                self.assertEqual(stream.read(), data)

    @unittest.skipUnless(sys.platform == 'darwin', 'requires APFS clone support')
    def test_prefix_identity_tracks_the_published_run_and_cache(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            payload = root / 'cli'
            payload.write_bytes(b'guest executable')
            cache = root / 'cache'
            staged = root / 'rootfs.tar'
            with patch.dict(os.environ, KYKEON_RECORD_PREFIX='1'):
                prefix = pack.clone_payload(cache, payload, '/usr/bin/cli', [], staged)
            with staged.open('ab') as f:
                f.write(b'private to this launch')
            pack.record_prefix(staged, prefix)
            run = staged.rename(root / 'run.tar').stat()
            values = list(map(int, (root / 'prefix.identity').read_text().split()))
            self.assertEqual(values[:3], [prefix.st_dev, prefix.st_ino, prefix.st_size])
            self.assertEqual(tuple(values[3:5]), divmod(prefix.st_mtime_ns, 10**9))
            self.assertEqual(tuple(values[5:7]), divmod(prefix.st_ctime_ns, 10**9))
            self.assertEqual(values[7:10], [run.st_dev, run.st_ino, run.st_size])
            self.assertEqual(tuple(values[10:]), divmod(run.st_mtime_ns, 10**9))

    def test_matches_merged_layers_and_falls_back_before_writing(self):
        with tempfile.TemporaryDirectory() as base:
            stage = Path(base)
            previous_mask = os.umask(0o077)
            self.addCleanup(os.umask, previous_mask)
            for name in ('offline-etc/resolv.conf', 'pi-root/lib/sample.so',
                         'pi-root/home/agent/.pi/models.json', 'home/agent/.config/jj/config.toml',
                         'jj-bin/kykeon-no-editor', 'home/agent/work/README.md'):
                path = stage / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(name)
                path.chmod(0o755 if 'editor' in name else 0o644)
            layers = [f'{stage}/offline-etc=/etc', '--dereference', f'{stage}/pi-root=/',
                      f'{stage}/jj-bin/kykeon-no-editor=/usr/bin/kykeon-no-editor',
                      f'{stage}/home/agent=/home/agent']
            baseline = subprocess.check_output([pack.PACKER, '-', *layers])
            data = io.BytesIO()
            self.assertTrue(pack.append_session(data, stage, layers))
            data.seek(0)
            self.assertEqual(inventory(io.BytesIO(baseline)), inventory(data))

            for extra in ([f'{stage}/workspace=/home/agent/work'], []):
                if not extra:
                    (stage / 'home/agent/link').symlink_to('work/README.md')
                output = io.BytesIO()
                self.assertFalse(pack.append_session(output, stage, layers + extra))
                self.assertEqual(output.getvalue(), b'')


if __name__ == '__main__':
    unittest.main()
