#!/usr/bin/env python3
"""Build a Kykeon agent root disk using a Linux amd64 sysroot and pinned upstream releases."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile


# URL, SHA-256, executable relative to the distribution (None for raw ELF).
RELEASES = {
    'codex': ('https://github.com/openai/codex/releases/download/rust-v0.169.0/codex-x86_64-unknown-linux-musl.tar.gz',
              '9af4d751fce183faedea629437d5252dbf458eeb04130cf4f97be844621ea985', 'codex-x86_64-unknown-linux-musl'),
    'claude': ('https://downloads.claude.ai/claude-code-releases/2.1.328/linux-x64-musl/claude',
               '641ef19622b485b5379491f10c5c60ebace53775f1cc700dce03b3d742bbb57a', None),
    'grok': ('https://x.ai/cli/grok-1.0.89-linux-x86_64',
             'a3dface51d9bdc71fd121e0481dd02d9b46a721f7a6b892f756480e9666eba1f', None),
    'muse': ('https://lookaside.facebook.com/lookaside/muse/download/?channel=muse&version=1.4.24-R9131.1&file=muse-x86-linux',
             'd752c45dce079ee29e118804b091d81ac2b1b89b67f317b4a162fa1af1206465', None),
    'opencode': ('https://github.com/anomalyco/opencode/releases/download/v1.19.6/opencode-linux-x64.tar.gz',
                 '47734e08968b30cc22a0bffb6d9feeed76ad4aa743213a12122040392d09a057', 'opencode'),
    'pi': ('https://github.com/earendil-works/pi/releases/download/v1.5.2/pi-linux-x64.tar.gz',
           '811c6f2c9e7aaee252b5404252e556fb713aa209c1f7f924226aa77d4ef70cb5', 'pi/pi'),
    'prime': ('https://github.com/PrimeIntellect-ai/prime-agent/releases/download/v0.10.5/prime-agent-0.10.5-linux-x64.tar.gz',
              'b9f653f4c32e83a2270f0b52edea6a72c7bdbd1f7b5c3e64c55e75157094f3b3', 'prime-agent'),
}


def verify(path, digest):
    with path.open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != digest:
            raise ValueError(f'upstream checksum mismatch for {path}')


def release_file(cache, local, url, digest):
    path = local or cache / digest
    if local or path.exists():
        verify(path, digest)
    else:
        cache.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=cache) as temp:
            incoming = Path(temp) / 'release'
            subprocess.run(['curl', '-fLsS', '--retry', '3', '-o', incoming, url], check=True)
            verify(incoming, digest)
            incoming.replace(path)
    return path


def stage_codex_helper(cache, directory):
    name = 'codex-code-mode-host-x86_64-unknown-linux-musl'
    archive = release_file(cache, None,
        f'https://github.com/openai/codex/releases/download/rust-v0.169.0/{name}.tar.gz',
        'cbed6a8d25e8268792b757767fbc76d4c62e84bcf8ee4a63f97547f0de3aaceb')
    with tarfile.open(archive) as tar, tar.extractfile(name) as src:
        helper = directory / 'codex-code-mode-host'
        with helper.open('wb') as dest:
            shutil.copyfileobj(src, dest)
        helper.chmod(0o755)


def stage_prime_python(cache, distribution):
    archive = release_file(cache, None,
        'https://github.com/astral-sh/python-build-standalone/releases/download/20261110/'
        'cpython-3.11.18%2B20261110-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz',
        '3288c54cea3db350052019b3f8b558dd8a3da8afa6fda573f5fd2bcb37635b4a')
    with tarfile.open(archive) as python:
        members = (entry for entry in python if not entry.name.startswith('python/share/'))
        python.extractall(distribution, members=members, filter='data')
    site = distribution / 'python/lib/python3.11/site-packages'
    subprocess.run(['uv', 'pip', 'install', '--no-config', '--no-python-downloads',
                    '--default-index', 'https://pypi.org/simple',
                    '--python-platform', 'x86_64-unknown-linux-gnu', '--python-version', '3.11',
                    '--only-binary', ':all:', '--no-deps', '--target', site, '-r',
                    Path(__file__).with_name('prime-requirements.txt')], check=True)
    shutil.copytree(distribution / 'prime-agent-runtime/src/rlm', site / 'rlm')


def stage_python_libraries(distribution, sysroot, root):
    # Python extension modules and wheels may dlopen their own ELF libraries.
    # Include each external DT_NEEDED dependency and its transitive dependencies.
    libdir = Path('lib/x86_64-linux-gnu')
    files = [p for p in distribution.rglob('*')
             if p.is_file() and not p.is_symlink() and (p.name.endswith('.so') or '.so.' in p.name or p.name == 'python3.11')]
    bundled = {p.name for p in distribution.rglob('*.so*')}
    seen = set()
    while files:
        batch, files = files[:128], files[128:]
        result = subprocess.run(['readelf', '-d', *batch], stdout=subprocess.PIPE, text=True,
                                stderr=subprocess.PIPE, check=True)
        for name in re.findall(r'\(NEEDED\).*?\[(.*?)\]', result.stdout):
            if name in seen:
                continue
            seen.add(name)
            if '/' in name:
                if name.startswith('$ORIGIN/') and Path(name).name in bundled:
                    continue
                raise ValueError(f'unexpected Python library path {name}')
            dest = root / libdir / name
            source = sysroot / libdir / name
            if not source.is_file():
                if name in bundled or name == 'ld-linux-x86-64.so.2':
                    continue
                raise ValueError(f'missing x86_64 Python runtime library {name} in {sysroot}')
            if not dest.exists():
                shutil.copy2(source, dest)
            files.append(dest)


def build(args, agent_args):
    source = args.sysroot / "usr/bin/dash"
    binary = None
    if args.agent != "sh":
        url, digest, binary = RELEASES[args.agent]
        source = release_file(args.cache, args.release, url, digest)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as temp:
        root = Path(temp)
        for name in ('home/agent/work', 'etc/kykeon', 'dev', 'proc', 'tmp', 'bin',
                     'usr/bin', 'lib/x86_64-linux-gnu', 'lib64'):
            (root / name).mkdir(parents=True, exist_ok=True)
        lib = Path('lib/x86_64-linux-gnu')
        for name in ('libc.so.6', 'libm.so.6', 'libpthread.so.0', 'librt.so.1',
                     'libdl.so.2', 'libtinfo.so.6', 'libselinux.so.1', 'libpcre2-8.so.0', 'libgcc_s.so.1', 'libstdc++.so.6', 'ld-linux-x86-64.so.2'):
            shutil.copy2(args.sysroot / lib / name, root / lib / name)
        shutil.copy2(root / lib / 'ld-linux-x86-64.so.2', root / 'lib64')
        shutil.copy2(args.sysroot / 'usr/bin/dash', root / 'bin/sh')
        for tool in ('bash', 'cat', 'ls', 'mkdir', 'rm', 'pwd', 'grep', 'env'):
            shutil.copy2(args.sysroot / 'usr/bin' / tool, root / 'bin' / tool)
        if args.agent == 'claude':
            musl = args.musl or args.sysroot / 'lib/x86_64-linux-musl/libc.so'
            for name in ('ld-musl-x86_64.so.1', 'libc.musl-x86_64.so.1'):
                shutil.copy2(musl, root / 'lib' / name)
        if binary:
            distribution = root / 'opt' / args.agent
            distribution.mkdir(parents=True)
            with tarfile.open(source) as archive:
                archive.extractall(distribution, filter='data')
            if args.agent == 'prime':
                stage_prime_python(args.cache, distribution)
                stage_python_libraries(distribution, args.sysroot, root)
            if args.agent == 'codex':
                stage_codex_helper(args.cache, distribution)
            executable = distribution / binary
            if args.agent == 'codex':
                executable = executable.rename(distribution / 'codex')
            command_name = 'prime-agent' if args.agent == 'prime' else args.agent
            (root / 'usr/bin' / command_name).symlink_to('/' + str(executable.relative_to(root)))
        else:
            executable = root / 'usr/bin' / args.agent
            shutil.copyfile(source, executable)
        executable.chmod(0o755)
        if args.overlay:
            shutil.copytree(args.overlay, root, dirs_exist_ok=True, symlinks=True)
        command = [sys.executable, Path(__file__).with_name('pack-x86-agent.py'),
                   '--root', root, '--output', args.output]
        defaults = {'HOME':'/home/agent', 'PATH':'/usr/bin:/bin', 'TERM':'xterm-256color', 'LANG':'C'}
        if args.agent == 'claude':
            # Use the JSC execution settings verified for Claude on Solo5.
            defaults.update(BUN_JSC_useConcurrentGC='false', BUN_JSC_useConcurrentJIT='false',
                            BUN_JSC_useDFGJIT='false')
        if args.agent == 'prime':
            defaults.update(PRIME_AGENT_KERNEL_PYTHON='/opt/prime/python/bin/python3.11',
                            PRIME_AGENT_BASH_SHELL='/bin/sh', PI_PACKAGE_DIR='/opt/prime',
                            PRIME_AGENT_CODING_AGENT_DIR='/home/agent/.prime/agent',
                            PI_OFFLINE='1', OPENBLAS_NUM_THREADS='1', OMP_NUM_THREADS='1')
        if args.agent == 'pi':
            defaults.update(PI_PACKAGE_DIR='/opt/pi/pi', PI_CODING_AGENT_DIR='/home/agent/.pi/agent',
                            PI_OFFLINE='1', PI_SKIP_VERSION_CHECK='1', PI_TELEMETRY='0')
        for setting in args.env:
            key, sep, value = setting.partition('=')
            if not sep or not key:
                raise ValueError('--env requires NAME=value')
            defaults[key] = value
        for key, value in defaults.items():
            command.extend(['--env', f'{key}={value}'])
        subprocess.run([*command, '--', '/' + str(executable.relative_to(root)), *agent_args], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('agent', choices=sorted([*RELEASES, 'sh']))
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--cache', type=Path, default=Path.home() / '.cache/kykeon/x86_64')
    parser.add_argument('--release', type=Path, help='local copy of the exact pinned vendor artifact')
    parser.add_argument('--sysroot', type=Path, default=Path('/'), help='Ubuntu/Debian x86_64 Linux root')
    parser.add_argument('--musl', type=Path, help='x86_64 musl libc for Claude')
    parser.add_argument('--overlay', type=Path, help='trusted guest files, including run-specific agent configuration')
    parser.add_argument('--env', action='append', default=[])
    options, arguments = sys.argv[1:], []
    if '--' in options:
        split = options.index('--')
        options, arguments = options[:split], options[split+1:]
    build(parser.parse_args(options), arguments)
