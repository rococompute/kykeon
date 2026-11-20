"""Shared Linux ARM64 ELF and sysroot utilities for guest CLI profiles."""
import os
from pathlib import PurePosixPath
import posixpath
import struct

LIB_DIRS = ("/lib/aarch64-linux-gnu", "/usr/lib/aarch64-linux-gnu", "/lib", "/usr/lib", "/lib64")


def elf_info(path):
    """Read PT_INTERP and DT_NEEDED/RUNPATH without executing a foreign binary."""
    with open(path, "rb") as f:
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
        headers = [struct.unpack("<IIQQQQQQ", f.read(56)) for _ in range(phnum)]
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
                        f.seek(off + strings - addr)
                        table = f.read(string_size)
                        break
                else:
                    raise ValueError(f"ELF string table is not file-backed: {path}")
                for tag, value in entries:
                    if tag in (1, 15, 29):
                        text = table[value:].split(b"\0", 1)[0].decode()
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


def runtime_libraries(payload, runtime, guest_dir):
    pending = [(p, guest_dir + "/" + p.relative_to(payload).as_posix())
               for p in payload.rglob("*") if p.is_file()]
    copied, seen = {}, set()
    while pending:
        host, guest = pending.pop()
        if guest in seen:
            continue
        seen.add(guest)
        info = elf_info(host)
        if info is None:
            continue
        interp, names, runpaths = info
        paths = [p.replace("${ORIGIN}", str(PurePosixPath(guest).parent)).replace("$ORIGIN", str(PurePosixPath(guest).parent))
                 for p in runpaths]
        required = [(interp, [interp])] if interp else []
        origin = str(PurePosixPath(guest).parent)
        required += [(name, [name.replace("${ORIGIN}", origin).replace("$ORIGIN", origin)] if "/" in name
                      else [str(PurePosixPath(d) / name) for d in paths + list(LIB_DIRS)]) for name in names]
        for name, candidates in required:
            for candidate in candidates:
                if not candidate.startswith("/"):
                    continue
                candidate = posixpath.normpath(candidate)
                if candidate.startswith(guest_dir + "/"):
                    source = rooted_file(payload, candidate[len(guest_dir):])
                else:
                    source = rooted_file(runtime, candidate)
                if source:
                    break
            else:
                raise ValueError(f"missing ARM64 runtime {name} required by {guest}; "
                                 f"provide a Linux sysroot with the profile's sysroot setting (currently {runtime})")
            if not candidate.startswith(guest_dir + "/"):
                copied[candidate] = source
            pending.append((source, candidate))
    return copied
