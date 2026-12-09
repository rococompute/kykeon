#!/usr/bin/env python3
"""Fetch/check/stage Prime's headless ARM64 profile and offline Python REPL."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import struct
import sys
import subprocess
import tarfile
import tempfile

from linux_payload import stage_runtime_libraries, compress_install_file, elf_info, runtime_libraries

HERE = Path(__file__).resolve().parents[1]
VERSION = '0.10.5'
URL = f'https://github.com/PrimeIntellect-ai/prime-agent/releases/download/v{VERSION}/prime-agent-{VERSION}-linux-arm64.tar.gz'
SHA256 = '8ddee5f1ed1a4443829944117509212f1294abbf0cbed22765f8a6efefaa2516'
PYTHON_VERSION = '3.11.18'
PYTHON_URL = 'https://github.com/astral-sh/python-build-standalone/releases/download/20261110/cpython-3.11.18%2B20261110-aarch64-unknown-linux-gnu-install_only_stripped.tar.gz'
PYTHON_SHA256 = '7e71f26a003949b57757e287f4f4b6689da07e7a229f5bbee7919c19ed77155d'
DEFAULT_PAYLOAD = HERE / 'payloads/dl/prime' / VERSION
DEFAULT_RUNTIME = HERE / 'payloads/dl/prime/sysroot'
REQUIREMENTS = HERE / 'scripts/prime-requirements.txt'
PROVIDERS = {'xai': ('/xai/v1', 'grok-4', 'openai-completions'),
             'anthropic': ('/anthropic', 'claude-sonnet-4-6', 'anthropic-messages'),
             'openai': ('/openai/v1', 'gpt-5.4', 'openai-responses')}


def normalized(name):
    return name.lower().replace('_', '-').replace('.', '-')


def requirements():
    return dict(line.strip().split('==', 1) for line in REQUIREMENTS.read_text().splitlines()
                if line.strip() and not line.startswith('#'))


def check_packages(site, required):
    import importlib.metadata

    installed = {}
    for distribution in importlib.metadata.distributions(path=[str(site)]):
        metadata = distribution.metadata
        name, version = metadata.get('Name'), metadata.get('Version')
        if name and version:
            installed[normalized(name)] = version
    for name, version in required.items():
        if installed.get(normalized(name)) != version:
            raise ValueError(f'Prime Python payload needs {name}=={version}; run fetch for a complete offline payload')


def check_cached_packages(site, required, payload_signature, cache):
    # The archive signature covers all package metadata, including symlink
    # targets. Requirements live outside the payload and must also match.
    key = hashlib.sha256(json.dumps(['package-check-v1', payload_signature, sorted(required.items())],
                                    separators=(',', ':')).encode()).hexdigest()
    stamp = cache / 'package-check'
    try:
        if stamp.read_bytes() == key.encode():
            return
    except OSError:
        pass
    check_packages(site, required)
    try:
        cache.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=cache) as temp:
            candidate = Path(temp) / 'package-check'
            candidate.write_bytes(key.encode())
            candidate.replace(stamp)
    except OSError:
        pass  # Read-only caches still validate every launch.


def dependencies(payload, runtime, *, elf_index=None, elf_inventory=None):
    for name in ('prime-agent', 'python/bin/python3.11'):
        binary = payload / name
        if not binary.is_file() or elf_info(binary) is None:
            raise ValueError(f'no Linux ARM64 {name} executable at {binary}; run scripts/prime-payload.py fetch')
    metadata = payload / 'KYKEON-PAYLOAD.json'
    if not metadata.is_file() or json.loads(metadata.read_text()).get('version') != VERSION:
        raise ValueError(f'expected the pinned Prime {VERSION} payload manifest')
    site = payload / 'python/lib/python3.11/site-packages'
    if not (site / 'rlm/repl.py').is_file():
        raise ValueError('Prime Python payload is missing the rlm.repl runtime')
    required = requirements()
    if elf_inventory is None or elf_index is None:
        check_packages(site, required)
    else:
        check_cached_packages(site, required, elf_inventory[0], elf_index.parent)
    return runtime_libraries(payload, runtime, '/opt/prime', elf_index=elf_index, elf_inventory=elf_inventory)


def stage(payload, runtime, destination, base, token, provider, model, link_payload=False, runtime_manifest=None, elf_inventory=None):
    index = HERE / 'build/prime-archive/elf-index.json' if link_payload else None
    if provider not in PROVIDERS:
        raise ValueError('KYKEON_PRIME_PROVIDER must be xai, anthropic or openai')
    libs = dependencies(payload, runtime, elf_index=index, elf_inventory=elf_inventory)
    route, default_model, api = PROVIDERS[provider]
    model = model or default_model
    target = destination / 'opt/prime'
    if link_payload:
        target.parent.mkdir(parents=True)
        target.symlink_to(payload.resolve(), target_is_directory=True)
    else:
        shutil.copytree(payload, target, symlinks=False)
    stage_runtime_libraries(libs, destination, runtime_manifest)
    config = destination / 'home/agent/.prime/agent'
    config.mkdir(parents=True, mode=0o700)
    data = {
        'models.json': {'providers': {provider: {
            'baseUrl': base.rstrip('/') + route, 'apiKey': token, 'api': api, 'authHeader': True,
            'models': [{'id': model, 'name': model, 'input': ['text'],
                        'contextWindow': 128000, 'maxTokens': 8192}],
        }}},
        'settings.json': {'defaultProvider': provider, 'defaultModel': model, 'shellPath': '/bin/sh',
                          'telemetry': {'enabled': False}},
    }
    for name, value in data.items():
        path = config / name
        path.write_text(json.dumps(value, indent=2) + '\n')
        path.chmod(0o600)


def verified_archive(path, url, digest, temporary):
    import urllib.request

    if path is None:
        path = temporary
        with urllib.request.urlopen(url, timeout=120) as source, path.open('wb') as target:
            shutil.copyfileobj(source, target)
    with path.open('rb') as source:
        actual = hashlib.file_digest(source, 'sha256').hexdigest()
    if actual != digest:
        raise ValueError(f'archive checksum mismatch: {path}')
    return path


def extract(archive, destination, python=False):
    with tarfile.open(archive, 'r:gz') as tar:
        members = []
        for member in tar.getmembers():
            path = PurePosixPath(member.name)
            if path.is_absolute() or '..' in path.parts:
                raise ValueError('unsafe payload archive path')
            # terminfo's case-distinct aliases loop on macOS case-insensitive
            # filesystems. They are not part of the headless Python runtime.
            if python and path.parts[:2] == ('python', 'share'):
                continue
            if python and (not path.parts or path.parts[0] != 'python'):
                raise ValueError('unexpected standalone Python archive layout')
            if not (member.isfile() or member.isdir() or member.issym() or member.islnk()):
                raise ValueError('unexpected payload archive member')
            members.append(member)
        tar.extractall(destination, members=members, filter='data')


def fetch(destination, archive, python_archive, runtime=DEFAULT_RUNTIME):
    if destination.exists():
        raise ValueError(f'destination already exists: {destination}; choose --payload for a new copy')
    if not shutil.which('uv'):
        raise ValueError('fetch requires the host uv command to stage Linux wheels; it is not used in the guest')
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.prime-fetch-', dir=destination.parent) as folder:
        folder = Path(folder)
        prime = verified_archive(archive, URL, SHA256, folder / 'prime.tar.gz')
        python = verified_archive(python_archive, PYTHON_URL, PYTHON_SHA256, folder / 'python.tar.gz')
        root = folder / 'payload'
        extract(prime, root)
        extract(python, root, python=True)
        for name in ('prime-agent', 'python/bin/python3.11'):
            if elf_info(root / name) is None:
                raise ValueError(f'archive is missing the ARM64 executable {name}')
        site = root / 'python/lib/python3.11/site-packages'
        subprocess.run(['uv', 'pip', 'install', '--no-config', '--no-python-downloads',
                        '--cache-dir', str(HERE / 'build/prime-uv-cache'),
                        '--default-index', 'https://pypi.org/simple', '--python-platform', 'aarch64-unknown-linux-gnu',
                        '--python-version', '3.11', '--only-binary', ':all:', '--no-deps',
                        '--target', str(site), '-r', str(REQUIREMENTS)], check=True)
        shutil.copytree(root / 'prime-agent-runtime/src/rlm', site / 'rlm')
        (root / 'KYKEON-PAYLOAD.json').write_text(json.dumps({
            'version': VERSION, 'url': URL, 'sha256': SHA256,
            'python': PYTHON_VERSION, 'python_url': PYTHON_URL, 'python_sha256': PYTHON_SHA256,
            'requirements_sha256': hashlib.sha256(REQUIREMENTS.read_bytes()).hexdigest(),
        }, indent=2) + '\n')
        compress_install_file(root / 'prime-agent')
        compress_install_file(root / 'python/bin/python3.11')
        root.rename(destination)
    if sys.platform == 'darwin':
        # The installed payload remains usable if preparation runs out of space.
        prepared = subprocess.run([sys.executable, HERE / 'scripts/pack-agent-root.py',
                                   '--prepare', destination, runtime])
        if prepared.returncode:
            print('Prime archive preparation deferred to first launch', file=sys.stderr)
    print(f'Prime {VERSION} and Python {PYTHON_VERSION} installed at {destination}')


def fetch_runtime(destination):
    spec = importlib.util.spec_from_file_location('debian_runtime', HERE / 'scripts/fetch-pi-runtime.py')
    runtime = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(runtime)
    runtime.PACKAGES = runtime.PACKAGES | {'libcrypt1'}
    runtime.fetch(destination)


def stage_for_run(payload, runtime, destination, base, link_payload, runtime_manifest, elf_inventory=None):
    provider = os.environ.get("KYKEON_PRIME_PROVIDER", "xai")
    token = os.environ.get('KYKEON_PRIME_RUN_TOKEN', '')
    if not token.startswith('mat_'):
        raise ValueError('stage requires a per-run KYKEON_PRIME_RUN_TOKEN')
    stage(payload, runtime, destination, base, token,
          provider, os.environ.get('KYKEON_PRIME_MODEL', ''), link_payload, runtime_manifest, elf_inventory)


def main(argv=None, *, elf_inventory=None):
    import argparse

    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--runtime-manifest", type=Path, help="write library layers for the archive packer")
    p.add_argument('action', choices=['fetch', 'fetch-runtime', 'check', 'stage'])
    p.add_argument('--payload', type=Path, default=Path(os.environ.get('KYKEON_PRIME_PAYLOAD', DEFAULT_PAYLOAD)))
    p.add_argument('--runtime', type=Path, default=Path(os.environ.get('KYKEON_PRIME_SYSROOT', DEFAULT_RUNTIME)))
    p.add_argument('--archive', type=Path)
    p.add_argument('--python-archive', type=Path)
    p.add_argument('--destination', type=Path)
    p.add_argument('--link-payload', action='store_true',
                   help='stage a host link for immediate dereferencing by the rootfs packer')
    p.add_argument('--base', default='http://broker.internal:18790')
    args = p.parse_args(argv)
    try:
        provider = os.environ.get('KYKEON_PRIME_PROVIDER', 'xai')
        if args.action in ('check', 'stage') and provider not in PROVIDERS:
            raise ValueError('KYKEON_PRIME_PROVIDER must be xai, anthropic or openai')
        if args.action == 'fetch':
            fetch(args.payload, args.archive, args.python_archive, args.runtime)
        elif args.action == 'fetch-runtime':
            fetch_runtime(args.runtime)
        elif args.action == 'check':
            libs = dependencies(args.payload, args.runtime)
            print(f'Prime {VERSION}: ARM64 payload/Python metadata found; {len(libs)} runtime libraries resolved (guest boot not checked)')
        else:
            if args.destination is None:
                p.error('stage requires --destination')
            stage_for_run(args.payload, args.runtime, args.destination, args.base,
                          args.link_payload, args.runtime_manifest, elf_inventory)
    except (OSError, ValueError, struct.error, tarfile.TarError, subprocess.CalledProcessError) as exc:
        p.exit(2, f'prime-payload: {exc}\n')


if __name__ == '__main__':
    main()
