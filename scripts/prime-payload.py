#!/usr/bin/env python3
"""Fetch/check/stage Prime's headless ARM64 profile and offline Python REPL."""
import argparse
import hashlib
import importlib.metadata
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import struct
import subprocess
import tarfile
import tempfile
import urllib.request

from linux_payload import elf_info, runtime_libraries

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


def dependencies(payload, runtime):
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
    installed = {}
    for distribution in importlib.metadata.distributions(path=[str(site)]):
        name = distribution.metadata.get('Name')
        if name and distribution.version:
            installed[normalized(name)] = distribution.version
    for name, version in requirements().items():
        if installed.get(normalized(name)) != version:
            raise ValueError(f'Prime Python payload needs {name}=={version}; run fetch for a complete offline payload')
    return runtime_libraries(payload, runtime, '/opt/prime')


def stage(payload, runtime, destination, base, token, provider, model):
    libs = dependencies(payload, runtime)
    if provider not in PROVIDERS:
        raise ValueError('KYKEON_PRIME_PROVIDER must be xai, anthropic or openai')
    route, default_model, api = PROVIDERS[provider]
    model = model or default_model
    shutil.copytree(payload, destination / 'opt/prime', symlinks=False)
    for guest, source in libs.items():
        target = destination / guest.lstrip('/')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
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


def fetch(destination, archive, python_archive):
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
        root.rename(destination)
    print(f'Prime {VERSION} and Python {PYTHON_VERSION} installed at {destination}')


def fetch_runtime(destination):
    spec = importlib.util.spec_from_file_location('debian_runtime', HERE / 'scripts/fetch-pi-runtime.py')
    runtime = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(runtime)
    runtime.PACKAGES = runtime.PACKAGES | {'libcrypt1'}
    runtime.fetch(destination)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['fetch', 'fetch-runtime', 'check', 'stage'])
    p.add_argument('--payload', type=Path, default=Path(os.environ.get('KYKEON_PRIME_PAYLOAD', DEFAULT_PAYLOAD)))
    p.add_argument('--runtime', type=Path, default=Path(os.environ.get('KYKEON_PRIME_SYSROOT', DEFAULT_RUNTIME)))
    p.add_argument('--archive', type=Path)
    p.add_argument('--python-archive', type=Path)
    p.add_argument('--destination', type=Path)
    p.add_argument('--base', default='http://broker.internal:18790')
    args = p.parse_args()
    try:
        provider = os.environ.get('KYKEON_PRIME_PROVIDER', 'xai')
        if args.action in ('check', 'stage') and provider not in PROVIDERS:
            raise ValueError('KYKEON_PRIME_PROVIDER must be xai, anthropic or openai')
        if args.action == 'fetch':
            fetch(args.payload, args.archive, args.python_archive)
        elif args.action == 'fetch-runtime':
            fetch_runtime(args.runtime)
        elif args.action == 'check':
            libs = dependencies(args.payload, args.runtime)
            print(f'Prime {VERSION}: ARM64 payload/Python metadata found; {len(libs)} runtime libraries resolved (guest boot not checked)')
        else:
            if args.destination is None:
                p.error('stage requires --destination')
            token = os.environ.get('KYKEON_PRIME_RUN_TOKEN', '')
            if not token.startswith('mat_'):
                raise ValueError('stage requires a per-run KYKEON_PRIME_RUN_TOKEN')
            stage(args.payload, args.runtime, args.destination, args.base, token,
                  provider, os.environ.get('KYKEON_PRIME_MODEL', ''))
    except (OSError, ValueError, struct.error, tarfile.TarError, subprocess.CalledProcessError) as exc:
        p.exit(2, f'prime-payload: {exc}\n')


if __name__ == '__main__':
    main()
