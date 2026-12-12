#!/usr/bin/env python3
"""Reuse the disjoint agent distribution and pack this launch's other layers."""
import errno
import fcntl
import hashlib
import json
import os
import shutil
from pathlib import Path
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import time

SCRIPTS = Path(__file__).resolve().parent
PACKER = SCRIPTS / 'mkrootfs.sh'


def hash_tree(digest, path, name, info, parents, guest_path=None, elf_files=None):
    digest.update(os.fsencode(name) + b'\0')
    digest.update(struct.pack('>QQQQqq', info.st_dev, info.st_ino, info.st_mode,
                              info.st_size, info.st_mtime_ns, info.st_ctime_ns))
    if stat.S_ISDIR(info.st_mode):
        key = (info.st_dev, info.st_ino)
        if key in parents:
            raise ValueError(f'directory symlink cycle at {path}')
        ancestors = parents | {key}
        with os.scandir(path) as entries:
            for entry in sorted(entries, key=lambda item: item.name):
                child = None
                # ELF discovery includes symlinks to files and skips symlink directories.
                if guest_path is not None and not (entry.is_symlink() and entry.is_dir()):
                    child = guest_path + '/' + entry.name
                hash_tree(digest, entry.path, entry.name, entry.stat(), ancestors, child, elf_files)
        digest.update(b'\0')
    elif guest_path is not None and stat.S_ISREG(info.st_mode):
        elf_files.append(guest_path)


def prepare_prime_scanner(cache):
    """Build the optional host helper while preparing the installed archive."""
    source = SCRIPTS / 'prime-tree-scan.c'
    compiler = shutil.which('cc')
    if not compiler or not source.is_file():
        return
    try:
        cache.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=cache) as temp:
            binary = Path(temp) / 'tree-scan-v1'
            subprocess.run([compiler, '-O2', source, '-o', binary], check=True)
            binary.replace(cache / binary.name)
    except (OSError, subprocess.CalledProcessError):
        pass  # Archive preparation also works with the portable walk.


def scan_prime_tree(scanner, source, guest, digest, files):
    updated = digest.copy()
    paths = []
    try:
        with subprocess.Popen([scanner, source], stdout=subprocess.PIPE) as process:
            with process.stdout as stream:
                while header := stream.read(4):
                    tag, = struct.unpack('>I', header)
                    if tag == 0:
                        if stream.read(1):
                            return None
                        break
                    length = tag & 0x7fffffff
                    if not 0 < length <= 32768:
                        return None
                    chunk = stream.read(length)
                    if len(chunk) != length:
                        return None
                    if tag >> 31:
                        if not chunk.endswith(b'\0'):
                            return None
                        if files is not None:
                            paths.extend(guest + os.fsdecode(name) for name in chunk[:-1].split(b'\0'))
                    else:
                        updated.update(chunk)
                else:
                    return None  # Missing the successful end-of-walk marker.
            if process.wait() != 0:
                return None
    except (OSError, struct.error):
        return None
    if files is not None:
        files.extend(paths)
    return updated


def payload_digest(source, guest, elf_files=None):
    digest = hashlib.sha256()
    mask = os.umask(0)
    os.umask(mask)
    for field in (os.fsencode(source), os.fsencode(guest), str(mask).encode(),
                  PACKER.read_bytes(), (SCRIPTS / 'archive-tree.py').read_bytes(),
                  (SCRIPTS / 'align-tar.py').read_bytes()):
        digest.update(field + b'\0')

    if sys.platform == 'darwin' and guest == '/opt/prime' and source.is_dir():
        scanner = SCRIPTS.parent / 'build/prime-archive/tree-scan-v1'
        if scanner.is_file():
            scanned = scan_prime_tree(scanner, source, guest, digest, elf_files)
            if scanned is not None:
                return scanned
    hash_tree(digest, source, '.', source.stat(), set(), guest if elf_files is not None else None, elf_files)
    return digest


def prime_compiler(source, guest):
    if guest != '/opt/prime' or os.environ.get('KYKEON_PRIME_BYTECODE') != '1':
        return None
    managed = SCRIPTS.parent / 'payloads/dl/prime/0.10.5'
    if source != managed.resolve():
        return None
    return shutil.which('python3.11')


def fingerprint(source, guest, helpers, scanned=None):
    digest = scanned.copy() if scanned is not None else payload_digest(source, guest)
    compiler = prime_compiler(source, guest)
    if compiler:
        for name in ('prime-bytecode.py', 'prime-bytecode-sources.txt'):
            digest.update((SCRIPTS / name).read_bytes() + b'\0')
        hash_tree(digest, compiler, compiler, os.stat(compiler), set())
    for spec in helpers:
        path = Path(spec.split('=', 1)[0])
        hash_tree(digest, path, spec, path.stat(), set())
    return digest.hexdigest()


def release_zero_blocks(stream):
    """Keep the archive bytes and offsets while releasing zero-filled APFS blocks."""
    fs = os.fstatvfs(stream.fileno())
    block = fs.f_frsize or fs.f_bsize
    zero = bytes(block)
    stream.seek(0)
    offset = 0
    start = None
    try:
        while chunk := stream.read(256 * block):
            for index in range(0, len(chunk), block):
                if chunk[index:index + block] == zero:
                    if start is None:
                        start = offset
                elif start is not None:
                    # Darwin F_PUNCHHOLE and its fpunchhole_t argument.
                    fcntl.fcntl(stream, 99, struct.pack('=IIqq', 0, 0, start, offset - start))
                    start = None
                offset += block
        if start is not None:
            fcntl.fcntl(stream, 99, struct.pack('=IIqq', 0, 0, start, offset - start))
    except OSError as exc:
        if exc.errno not in (errno.ENOTSUP, errno.ENOTTY, errno.EINVAL, errno.ENOSYS, errno.ENOSPC):
            raise


def prime_bytecode_layers(source, guest, temporary):
    compiler = prime_compiler(source, guest)
    if not compiler:
        return []
    overlay = temporary / 'bytecode'
    try:
        result = subprocess.run([compiler, '-I', '-S', SCRIPTS / 'prime-bytecode.py',
                                 source / 'python/lib/python3.11', overlay])
    except OSError:
        return []
    if result.returncode:
        # A failed verification may have produced a partial overlay.
        shutil.rmtree(overlay, ignore_errors=True)
        return []
    return [f'{overlay}={guest}/python/lib/python3.11']


def clone_payload(cache, source, guest, helpers, output, scanned=None):
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    base, stamp = cache / 'prefix.tar', cache / 'fingerprint'
    with (cache / 'lock').open('ab') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        key = fingerprint(source, guest, helpers, scanned)
        if not (base.is_file() and stamp.exists() and stamp.read_text() == key):
            with tempfile.TemporaryDirectory(dir=cache) as temp:
                packed = Path(temp) / 'prefix.tar'
                layers = ['--archive-tree', f'{source}={guest}', *helpers]
                layers.extend(prime_bytecode_layers(source, guest, Path(temp)))
                subprocess.run([PACKER, packed, *layers], stdout=subprocess.DEVNULL, check=True)
                with tarfile.open(packed) as archive:
                    for _ in archive:
                        pass
                    end = archive.offset
                with packed.open('r+b') as stream:
                    stream.truncate(end)
                    if sys.platform == 'darwin':
                        release_zero_blocks(stream)
                if key != fingerprint(source, guest, helpers):
                    return False
                # An interrupted replacement can leave an unmarked prefix.
                (Path(temp) / 'stamp').write_text(key)
                stamp.unlink(missing_ok=True)
                packed.replace(base)
                (Path(temp) / 'stamp').replace(stamp)
        if output is not None:
            subprocess.run(['/bin/cp', '-c', base, output], check=True)
            if os.environ.get('KYKEON_RECORD_PREFIX') == '1':
                return base.stat()
    return True


def record_prefix(output, prefix):
    # mv publishes the same run inode. The tender checks its final size and
    # mtime together with the identity of the prefix locked during cloning.
    run = os.stat(output)
    fields = (prefix.st_dev, prefix.st_ino, prefix.st_size,
              *divmod(prefix.st_mtime_ns, 10**9), *divmod(prefix.st_ctime_ns, 10**9),
              run.st_dev, run.st_ino, run.st_size, *divmod(run.st_mtime_ns, 10**9))
    Path(output).with_name('prefix.identity').write_text(' '.join(map(str, fields)) + '\n')


def append_session(dest, stage, layers):
    """Write the launcher's private configuration directly into the cloned tar."""
    sources = {'offline-etc': '/etc', 'etc/kykeon': '/etc/kykeon', 'home/agent': '/home/agent',
               'jj-bin/kykeon-no-editor': '/usr/bin/kykeon-no-editor'}
    allowed = {f'{stage / name}={guest}': (stage / name, guest) for name, guest in sources.items()}
    entries = {name: None for name in ('.', './tmp', './usr', './usr/bin', './home', './home/agent')}
    def collect(path, name):
        info = path.lstat()
        if stat.S_ISDIR(info.st_mode):
            previous = entries.get(name)
            if previous and not stat.S_ISDIR(previous[1].st_mode):
                return False
            entries[name] = (path, info)
            return all(collect(child, name + '/' + child.name) for child in path.iterdir())
        if stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and name not in entries:
            entries[name] = (path, info)
            return True
        return False

    index = 0
    while index < len(layers):
        spec = layers[index]
        if spec == '--dereference' and index + 1 < len(layers):
            index += 1
            path, _, guest = layers[index].partition('=')
            source = Path(path)
            if guest != '/' or source.parent != stage or source.name not in ('prime-root', 'pi-root', 'opencode-root'):
                return False
        elif spec in allowed:
            source, guest = allowed[spec]
        else:
            return False
        index += 1
        target = ('.' + guest).rstrip('/')
        if not collect(source, target):
            return False
        while '/' in target:
            target = target.rsplit('/', 1)[0]
            entries.setdefault(target, None)

    mask = os.umask(0)
    os.umask(mask)
    now = int(time.time())
    with tarfile.open(fileobj=dest, mode='w|', format=tarfile.PAX_FORMAT) as archive:
        for name, source in sorted(entries.items()):
            info = tarfile.TarInfo(name)
            info.uid = info.gid = 1000
            info.mtime = now
            mode = source[1].st_mode if source else stat.S_IFDIR | 0o777
            info.mode = mode & 0o777 & ~mask
            if stat.S_ISDIR(mode):
                info.type = tarfile.DIRTYPE
                archive.addfile(info)
            else:
                info.size = source[1].st_size
                with source[0].open('rb') as stream:
                    archive.addfile(info, stream)
    return True


def installed_jj():
    from linux_payload import JJ_PAYLOAD, checked_jj
    try:
        return checked_jj(JJ_PAYLOAD)
    except (ValueError, OSError):
        return None


def stage_jj(stage):
    binary = installed_jj()
    if binary is None:
        print("agent.sh: no jj payload, so the image has no jj and git stays stubbed "
              "(python3 scripts/jj-payload.py fetch)", file=sys.stderr)
        return []
    config = stage / "home/agent/.config/jj/config.toml"
    config.parent.mkdir(parents=True, exist_ok=True)
    config.write_text("""[user]
name = "Kykeon Agent"
email = "agent@kykeon.invalid"

[ui]
paginate = "never"
# no interactive editor in the guest: say so instead of hanging
editor = "kykeon-no-editor"
diff-editor = "kykeon-no-editor"
merge-editor = "kykeon-no-editor"
""")
    editor = stage / "jj-bin/kykeon-no-editor"
    editor.parent.mkdir(exist_ok=True)
    editor.write_text("""#!/bin/sh
echo "kykeon: there is no interactive editor here; pass the message with -m (jj describe -m MSG, jj commit -m MSG)" >&2
exit 1
""")
    editor.chmod(0o755)
    return [f"{binary}=/usr/bin/jj", f"{editor}=/usr/bin/kykeon-no-editor"]


def stage_profile(stage, name, base, cached):
    from importlib import import_module
    if name not in ('pi', 'opencode', 'prime'):
        raise ValueError(f'unknown staged profile: {name}')
    root = stage / (name + '-root')
    module = import_module(name + '-payload')
    prefix = f'KYKEON_{name.upper()}_'
    source = Path(os.environ.get(prefix + 'PAYLOAD', module.DEFAULT_PAYLOAD))
    runtime = Path(os.environ.get(prefix + 'SYSROOT', module.DEFAULT_RUNTIME))
    manifest = stage / 'runtime-libraries.json' if cached else None
    scanned = None
    options = {}
    try:
        if name in ('pi', 'prime') and cached and sys.platform == 'darwin':
            try:
                resolved = source.resolve(strict=True)
                files = []
                digest = payload_digest(resolved, f'/opt/{name}', files)
            except OSError:
                pass  # Let the normal stager validate the configured payload.
            else:
                source = resolved
                scanned = (source, f'/opt/{name}', digest)
                options['elf_inventory'] = (digest.hexdigest(), files)
        module.stage_for_run(source, runtime, root, base, link_payload=True, runtime_manifest=manifest, **options)
    except (OSError, ValueError, struct.error, tarfile.TarError, subprocess.CalledProcessError) as exc:
        print(f'{name}-payload: {exc}', file=sys.stderr)
        raise SystemExit(2) from exc
    finally:
        os.environ.pop(f'KYKEON_{name.upper()}_RUN_TOKEN', None)

    layers = ['--dereference', f'{root}=/']
    if cached:
        payload = stage / (name + '-payload')
        (root / 'opt' / name).rename(payload)
        layers.extend(['--runtime-libraries', str(manifest), '--archive-tree', f'{payload}=/opt/{name}'])
    return layers, scanned


def main():
    cache = SCRIPTS.parent / 'build/prime-archive'
    if sys.argv[1:2] == ['--prepare']:
        if len(sys.argv) not in (3, 4):
            sys.exit('usage: pack-agent-root.py --prepare SOURCE [RUNTIME]')
        if sys.platform == 'darwin':
            os.umask(0o077)  # Match agent.sh's archive permissions.
            jj = installed_jj() if os.environ.get('KYKEON_JJ') != '0' else None
            helpers = [f'{jj}=/usr/bin/jj'] if jj else []
            from linux_payload import runtime_archive_layers, runtime_libraries
            source = Path(sys.argv[2]).resolve(strict=True)
            runtime = Path(sys.argv[3]) if len(sys.argv) == 4 else SCRIPTS.parent / 'payloads/dl/prime/sysroot'
            prepare_prime_scanner(cache)
            if runtime.is_dir():
                files = []
                scanned = payload_digest(source, '/opt/prime', files)
                libraries = runtime_libraries(source, runtime, '/opt/prime', elf_index=cache / 'elf-index.json',
                                              elf_inventory=(scanned.hexdigest(), files))
                helpers.extend(sorted(runtime_archive_layers(libraries).values()))
                clone_payload(cache, source, '/opt/prime', helpers, None, scanned)
        return
    output, *layers = sys.argv[1:]
    scanned = None
    for option in ('--archive-profile', '--merged-profile'):
        if option in layers:
            index = layers.index(option)
            name, base = layers[index + 1:index + 3]
            profile_layers, scanned = stage_profile(Path(output).parent, name, base, option == '--archive-profile')
            layers[index:index + 3] = profile_layers
            break
    if '--agent-jj' in layers:
        index = layers.index('--agent-jj')
        layers[index:index + 1] = stage_jj(Path(output).parent)
    runtime = []
    if '--runtime-libraries' in layers:
        index = layers.index('--runtime-libraries')
        runtime = json.loads(Path(layers[index + 1]).read_text())
        layers[index:index + 2] = runtime
    if sys.platform == 'darwin' and '--archive-tree' in layers:
        index = layers.index('--archive-tree')
        src, guest = layers[index + 1].split('=', 1)
        if guest not in ('/opt/pi', '/opt/opencode', '/opt/prime', '/usr/bin/codex',
                         '/usr/bin/claude', '/usr/bin/grok', '/usr/bin/muse'):
            raise ValueError(f'unexpected distribution path: {guest}')
        cache = SCRIPTS.parent / 'build' / (guest.split('/')[-1] + '-archive')
        suffix = layers[:index] + layers[index + 2:]
        # Only the launcher's pinned, disjoint executable/library layers are
        # reusable. Configuration, tokens and workspace files remain per-run.
        targets = {'/usr/bin/jj', '/usr/bin/codex-code-mode-host',
                   '/lib/ld-musl-aarch64.so.1', '/lib/libc.musl-aarch64.so.1'}
        helpers = [spec for spec in suffix if spec.partition('=')[2] in targets
                   and spec not in runtime and Path(spec.partition('=')[0]).is_relative_to(SCRIPTS.parent / 'payloads/dl')]
        helpers.extend(runtime)
        try:
            source = Path(src).resolve(strict=True)
            digest = scanned[2] if scanned and scanned[:2] == (source, guest) else None
            reused = clone_payload(cache, source, guest, helpers, output, digest)
        except (OSError, subprocess.CalledProcessError, tarfile.TarError) as exc:
            print(f'Agent archive cache unavailable ({exc})', file=sys.stderr)
            reused = False
        if reused:
            # The cloned prefix ends on a tar record boundary. Stream the
            # remaining entries directly into it so the run needs one suffix.
            with open(output, 'ab') as dest:
                # APFS clones can inherit a public cache mode despite the launcher's umask.
                os.fchmod(dest.fileno(), 0o600)
                remaining = [spec for spec in suffix if spec not in helpers]
                if not append_session(dest, Path(output).parent, remaining):
                    subprocess.run([PACKER, '-', *remaining], stdout=dest, check=True)
                dest.truncate((dest.tell() + 32767) // 32768 * 32768)
            if isinstance(reused, os.stat_result):
                try:
                    record_prefix(output, reused)
                except OSError:
                    pass  # The completed run archive is self-contained.
            return
    os.execv(PACKER, [str(PACKER), output, *layers])


if __name__ == '__main__':
    main()
