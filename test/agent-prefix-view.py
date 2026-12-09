#!/usr/bin/env python3
"""Exercise Prime's cache identity and stream boundaries with the local HVF tender."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOLO5 = (ROOT / 'build/local-solo5').resolve()
spec = importlib.util.spec_from_file_location('pack_agent', ROOT / 'scripts/pack-agent-root.py')
pack = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pack)


def prepare(directory, case):
    disk = directory / 'disk'
    prefix = directory / 'prefix'
    page = os.sysconf('SC_PAGESIZE')
    size = {'unaligned': 65536 + 512, 'short': page - 1}.get(case, 65536)
    # Deliberately use different bytes to identify which descriptor serves a read.
    disk.write_bytes(b'D' * (65536 + page))
    prefix.write_bytes(b'P' * size)
    pack.record_prefix(disk, prefix.stat())
    identity = (directory / 'prefix.identity').read_text().strip()
    if case == 'malformed':
        identity += ' 1'
    elif case.startswith(('modified-', 'replaced-')):
        path = disk if case.endswith('-run') else prefix
        if case.startswith('modified-'):
            info = path.stat()
            os.utime(path, ns=(info.st_atime_ns, info.st_mtime_ns + 1000000))
        else:
            replacement = directory / 'replacement'
            replacement.write_bytes(path.read_bytes())
            replacement.replace(path)
    elif case == 'missing':
        prefix.unlink()
    elif case == 'symlink':
        target = prefix.rename(directory / 'target')
        prefix.symlink_to(target)
    return disk, prefix, identity


def main():
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        guest = root / 'probe.hvt'
        subprocess.run([SOLO5 / 'toolchain/bin/aarch64-solo5-none-static-cc',
                        '-I' + str(SOLO5 / 'include'), '-z', 'solo5-abi=hvt',
                        Path(__file__).with_suffix('.c'), SOLO5 / 'tests/test_blk/manifest.o',
                        '-o', guest], check=True)
        for case in ('matching', 'unaligned', 'short', 'malformed', 'replaced-prefix',
                     'modified-prefix', 'replaced-run', 'modified-run', 'missing', 'symlink'):
            directory = root / case
            directory.mkdir()
            disk, prefix, identity = prepare(directory, case)
            expected = 'P' if case in ('matching', 'unaligned') else 'D'
            env = dict(os.environ, SOLO5_HVT_READONLY_BLOCK='storage',
                       SOLO5_HVT_BLOCK_PREFIX=str(prefix), SOLO5_HVT_BLOCK_PREFIX_ID=identity)
            proc = subprocess.run([SOLO5 / 'tenders/hvt/solo5-hvt', '--mem=64',
                                   '--block:storage=' + str(disk), '--', guest, expected],
                                  env=env, capture_output=True, timeout=20)
            if proc.returncode or b'SUCCESS' not in proc.stdout:
                raise RuntimeError(f'{case} failed: {proc.returncode} {proc.stderr!r}')
            print(json.dumps(dict(case=case, first_page=expected, private_tail='D')))


if __name__ == '__main__':
    main()
