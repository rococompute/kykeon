"""Shared Linux ARM64 ELF and sysroot utilities for guest CLI profiles."""
from functools import cache
import os
from pathlib import Path, PurePosixPath
import posixpath
import struct

LIB_DIRS = ("/lib/aarch64-linux-gnu", "/usr/lib/aarch64-linux-gnu", "/lib", "/usr/lib", "/lib64")


JJ_VERSION = "0.47.1"
JJ_PAYLOAD = Path(__file__).resolve().parents[1] / "payloads/dl/jj" / JJ_VERSION


def checked_jj(payload):
    import json

    binary = payload / "jj"
    manifest = payload / "KYKEON-PAYLOAD.json"
    if not binary.is_file() or not manifest.is_file():
        raise ValueError(f"no jj {JJ_VERSION} at {payload}; run python3 scripts/jj-payload.py fetch")
    metadata = json.loads(manifest.read_text())
    if not isinstance(metadata, dict) or metadata.get("version") != JJ_VERSION:
        raise ValueError(f"{manifest} is not for jj {JJ_VERSION}; run python3 scripts/jj-payload.py fetch")
    with binary.open("rb") as stream:
        if stream.read(4) != b"\x7fELF":
            raise ValueError(f"{binary} is not an ELF executable")
    return binary


def runtime_archive_layers(libraries):
    layers = {}
    for guest, source in libraries.items():
        path = source.resolve(strict=True)
        if "=" not in str(path):  # mkrootfs separates a source and destination with '='.
            layers[guest] = f"{path}={guest}"
    return layers


def stage_runtime_libraries(libraries, destination, manifest):
    """Hand resolved libraries to the archive cache or copy into a standalone stage."""
    import json
    import shutil

    layers = {}
    if manifest is not None:
        layers = runtime_archive_layers(libraries)
        manifest.write_text(json.dumps(sorted(layers.values())))
    for guest, source in libraries.items():
        if guest in layers:
            continue
        target = destination / guest.lstrip("/")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)


def compress_install_file(path):
    """Compact a newly staged executable before publishing the installation."""
    import sys
    if sys.platform != "darwin":
        return
    import hashlib
    import stat
    import subprocess
    import tempfile
    original = path.lstat()
    if not stat.S_ISREG(original.st_mode) or original.st_nlink != 1 or original.st_size < 1048576:
        return
    try:
        with tempfile.TemporaryDirectory(dir=path.parent) as temp:
            candidate = Path(temp) / "compressed"
            subprocess.run(["/usr/bin/ditto", "--hfsCompression", path, candidate], check=True)
            compact = candidate.stat()
            if (compact.st_size != original.st_size or compact.st_mode != original.st_mode
                    or compact.st_blocks >= original.st_blocks):
                return
            with path.open("rb") as source, candidate.open("rb") as copy:
                if hashlib.file_digest(source, "sha256").digest() != hashlib.file_digest(copy, "sha256").digest():
                    return
            candidate.replace(path)
    except (OSError, subprocess.CalledProcessError):
        # The verified download remains usable on volumes without compression.
        pass


def elf_info(path):
    """Read PT_INTERP and DT_NEEDED/RUNPATH without executing a foreign binary."""
    with open(path, "rb", buffering=0) as f:
        head = f.read(64)
        if not head.startswith(b"\x7fELF"):
            return None
        if len(head) != 64 or head[4:6] != b"\x02\x01" or struct.unpack_from("<H", head, 18)[0] != 183:
            raise ValueError(f"not a Linux ARM64 little-endian ELF: {path}")
        phoff = struct.unpack_from("<Q", head, 32)[0]
        phsize, phnum = struct.unpack_from("<HH", head, 54)
        if phsize != 56 or phnum > 4096:
            raise ValueError(f"invalid ELF program headers: {path}")
        f.seek(phoff)
        table = f.read(phnum * phsize)
        if len(table) != phnum * phsize:
            raise ValueError(f"truncated ELF program headers: {path}")
        headers = list(struct.iter_unpack("<IIQQQQQQ", table))
        interpreter, needed, search = None, [], []
        for typ, _, offset, _, _, size, _, _ in headers:
            if typ == 3:
                if size > 4096:
                    raise ValueError(f"invalid ELF interpreter: {path}")
                f.seek(offset)
                interpreter = f.read(size).rstrip(b"\0").decode()
            if typ == 2:
                f.seek(offset)
                if size > 1024 * 1024:
                    raise ValueError(f"invalid ELF dynamic section: {path}")
                dynamic = f.read(size)
                entries = []
                for pos in range(0, len(dynamic) - 15, 16):
                    tag, value = struct.unpack_from("<qQ", dynamic, pos)
                    if tag == 0:
                        break
                    entries.append((tag, value))
                strings = next((v for t, v in entries if t == 5), None)
                string_size = next((v for t, v in entries if t == 10), 0)
                if strings is None:
                    continue
                for ptyp, _, off, addr, _, filesz, _, _ in headers:
                    if ptyp == 1 and addr <= strings < addr + filesz:
                        if not 0 < string_size <= min(16 * 1024 * 1024, filesz - (strings - addr)):
                            raise ValueError(f"invalid ELF string table: {path}")
                        # DT_NEEDED, DT_RPATH and DT_RUNPATH usually refer to the
                        # tail of .dynstr. Earlier symbol names are unused here.
                        first = min((v for t, v in entries if t in (1, 15, 29) and v < string_size),
                                    default=string_size)
                        f.seek(off + strings - addr + first)
                        table = f.read(string_size - first)
                        break
                else:
                    raise ValueError(f"ELF string table is not file-backed: {path}")
                for tag, value in entries:
                    if tag in (1, 15, 29):
                        text = table[value - first:].split(b"\0", 1)[0].decode()
                        if tag == 1:
                            needed.append(text)
                        else:
                            search.extend(text.split(":"))
        return interpreter, needed, search


def rooted_file(root, guest_path):
    """Resolve Linux absolute symlinks inside a sysroot, never against the host /."""
    parts, pending, hops = [], list(PurePosixPath(guest_path).parts), 0
    while pending:
        part = pending.pop(0)
        if part in ("/", ".", ""):
            continue
        if part == "..":
            if not parts:
                raise ValueError("runtime path escapes sysroot")
            parts.pop()
            continue
        path = root.joinpath(*parts, part)
        if path.is_symlink():
            hops += 1
            if hops > 40:
                raise ValueError(f"runtime symlink loop: {guest_path}")
            target = PurePosixPath(os.readlink(path))
            if target.is_absolute():
                parts = []
            pending = list(target.parts) + pending
        else:
            parts.append(part)
    path = root.joinpath(*parts)
    return path if path.is_file() else None


def payload_files(payload, guest_dir, indexed):
    import hashlib

    names = []
    digest = hashlib.sha256(b"elf-index-v1\0") if indexed else None
    directories = [(payload, guest_dir)]
    while directories:
        directory, guest = directories.pop()
        with os.scandir(directory) as entries:
            for entry in (sorted(entries, key=lambda e: e.name) if indexed else entries):
                name = posixpath.join(guest, entry.name)
                if entry.is_dir(follow_symlinks=False):
                    directories.append((entry.path, name))
                elif entry.is_file():
                    names.append(name)
                    if indexed:
                        st = entry.stat()
                        digest.update(os.fsencode(name) + b'\0')
                        digest.update(struct.pack('>QQQqq', st.st_dev, st.st_ino, st.st_size,
                                                  st.st_mtime_ns, st.st_ctime_ns))
    return (digest.hexdigest() if indexed else None), names


def runtime_libraries(payload, runtime, guest_dir, *, elf_index=None, elf_inventory=None):
    # On cached Pi and Prime launches the archive fingerprint walk supplies the
    # actual guest filenames. Both paths inspect the same eligible ELF inputs.
    signature, names = (elf_inventory if elf_inventory is not None else
                        payload_files(payload, guest_dir, elf_index is not None))
    index_hit = False
    if elf_index is not None:
        import json
        import tempfile
        try:
            saved = json.loads(elf_index.read_text())
            if saved["signature"] == signature and isinstance(saved["elfs"], list):
                known = set(saved["elfs"])
                names = [name for name in names if name in known]
                index_hit = True
        except (OSError, ValueError, TypeError, KeyError):
            pass
    # posixpath.join keeps the directory's trailing separators when building names.
    prefix = guest_dir if not guest_dir or guest_dir.endswith("/") else guest_dir + "/"
    pending = [(os.path.join(payload, name.removeprefix(prefix)), name) for name in names]
    found = []
    resolve = cache(rooted_file)
    copied, seen = {}, set()
    while pending:
        host, guest = pending.pop()
        if guest in seen:
            continue
        seen.add(guest)
        info = elf_info(host)
        if info is None:
            continue
        if elf_index is not None and not index_hit and guest.startswith(guest_dir + "/"):
            found.append(guest)
        interp, names, runpaths = info
        origin = posixpath.dirname(guest)
        paths = [p.replace("${ORIGIN}", origin).replace("$ORIGIN", origin) for p in runpaths]
        required = [(interp, [interp])] if interp else []
        required += [(name, [name.replace("${ORIGIN}", origin).replace("$ORIGIN", origin)] if "/" in name
                      else [posixpath.join(d, name) for d in paths + list(LIB_DIRS)]) for name in names]
        for name, candidates in required:
            for candidate in candidates:
                if not candidate.startswith("/"):
                    continue
                candidate = posixpath.normpath(candidate)
                if candidate.startswith(guest_dir + "/"):
                    source = resolve(payload, candidate[len(guest_dir):])
                else:
                    source = resolve(runtime, candidate)
                if source:
                    break
            else:
                raise ValueError(f"missing ARM64 runtime {name} required by {guest}; "
                                 f"provide a Linux sysroot with the profile's sysroot setting (currently {runtime})")
            if not candidate.startswith(guest_dir + "/"):
                copied[candidate] = source
            pending.append((source, candidate))
    if elf_index is not None and not index_hit:
        try:
            elf_index.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(dir=elf_index.parent) as tmp:
                new_index = Path(tmp) / "index"
                new_index.write_text(json.dumps(dict(signature=signature, elfs=found)))
                new_index.replace(elf_index)
        except OSError:
            pass  # A read-only or full cache leaves ordinary dependency checking available.
    return copied
