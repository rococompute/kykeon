"""Describe an overlay-free payload for bsdtar to stream from its source files."""
import os
import re
import stat
import sys
import time
from pathlib import Path


def escape(path):
    # mtree reads octal byte escapes, including for spaces and newlines.
    return re.sub(rb"[^a-zA-Z0-9/_.+-]", lambda m: b"\\%03o" % m[0][0], os.fsencode(path))


def describe(out, source, guest, mask, timestamp, ancestors):
    info = source.stat()
    fields = escape(guest) + b" uid=1000 gid=1000 mode=%o time=%d" % (
        info.st_mode & 0o777 & ~mask, timestamp)
    if stat.S_ISREG(info.st_mode):
        out.write(fields + b" type=file nlink=1 contents=" + escape(source) + b"\n")
    elif stat.S_ISDIR(info.st_mode):
        identity = (info.st_dev, info.st_ino)
        if identity in ancestors:
            raise ValueError(f"directory symlink cycle at {source}")
        out.write(fields + b" type=dir\n")
        for child in source.iterdir():
            describe(out, child, guest + "/" + child.name, mask, timestamp, ancestors | {identity})
    else:
        raise ValueError(f"unsupported payload member {source}")


if __name__ == "__main__":
    source, guest, mask, manifest = sys.argv[1:]
    with open(manifest, "ab") as out:
        if out.tell() == 0:
            out.write(b"#mtree\n")
        describe(out, Path(source).absolute(), "." + guest, int(mask, 8), int(time.time()), set())
