#!/usr/bin/env python3
"""align-tar.py TAR [MIN_BYTES]

Rewrite a pax tar so that every regular file of at least MIN_BYTES (default
256 KiB) starts on a 16 KiB boundary of the archive. The tender can then back
the guest pages that a program loads from such a file with copy-on-write
pages of the rootfs file (HVT_HYPERCALL_USER_MEMORY_MAP), shared between
every guest that runs the same program, instead of a private copy each.

Padding is a pax "comment" record, which readers ignore. When the member
already has a pax header, the record is added to it, since the guest's loader
keeps only the records of the pax header immediately before a member. The
rewrite replaces TAR atomically, and leaves an already aligned archive
byte for byte unchanged.
"""
import os
import sys
import tempfile

BLOCK = 512
ALIGN = 16384
DEFAULT_MIN = 256 * 1024
REGULAR = (b'0', b'\0', b'7')
# Headers that describe the member after them.
PREFIX_TYPES = (b'x', b'L', b'K')


def blocks(size):
    return (size + BLOCK - 1) // BLOCK * BLOCK


def header_size(header):
    field = header[124:136]
    if field[0] & 0x80:
        return int.from_bytes(field[1:], 'big')
    text = field.replace(b'\0', b' ').strip()
    return int(text, 8) if text else 0


def with_size(header, size):
    header = bytearray(header)
    header[124:136] = b'%011o\0' % size
    header[148:156] = b' ' * 8
    header[148:156] = b'%06o\0 ' % sum(header)
    return bytes(header)


def pax_header():
    header = bytearray(BLOCK)
    name = b'./PaxHeaders/padding'
    header[0:len(name)] = name
    header[100:108] = b'0000644\0'
    header[108:116] = b'0001750\0'
    header[116:124] = b'0001750\0'
    header[136:148] = b'00000000000\0'
    header[156:157] = b'x'
    header[257:265] = b'ustar\x0000'
    assert len(header) == BLOCK
    return bytes(header)


def comment(length):
    """A pax record of exactly (length) bytes, length >= 12."""
    digits = len(str(length))
    value = length - digits - len(' comment=\n')
    if len(str(length)) != digits or value < 0:
        raise ValueError(length)
    return b'%d comment=%s\n' % (length, b'0' * value)


def padded(position, prefix, member):
    """Prefix headers for (member) so its data starts aligned at (position)."""
    pax_at = next((i for i, (header, _) in enumerate(prefix) if header[156:157] == b'x'), None)
    if pax_at is None:
        prefix = [(pax_header(), b'')] + prefix
        pax_at = 0
    header, records = prefix[pax_at]
    others = sum(BLOCK + blocks(len(data)) for i, (_, data) in enumerate(prefix) if i != pax_at)
    fixed = position + BLOCK + others + BLOCK
    count = (len(records) + 12 + BLOCK - 1) // BLOCK
    while (fixed + count * BLOCK) % ALIGN:
        count += 1
    records += comment(count * BLOCK - len(records))
    prefix[pax_at] = (with_size(header, len(records)), records)
    return prefix


def record_size(length):
    """The tar record size the original archive was padded to."""
    record = BLOCK
    while record < 1 << 20 and length % (record * 2) == 0:
        record *= 2
    return record


def rewrite(source, out, minimum):
    record = record_size(os.fstat(source.fileno()).st_size)
    position = 0
    prefix = []
    changed = False

    def emit(header, data):
        nonlocal position
        out.write(header)
        out.write(data + b'\0' * (blocks(len(data)) - len(data)))
        position += BLOCK + blocks(len(data))

    while True:
        header = source.read(BLOCK)
        if len(header) < BLOCK or header == b'\0' * BLOCK:
            for pending in prefix:
                emit(*pending)
            break
        size = header_size(header)
        kind = header[156:157]
        if kind in PREFIX_TYPES:
            prefix.append((header, source.read(blocks(size))[:size]))
            continue
        ahead = sum(BLOCK + blocks(len(data)) for _, data in prefix)
        if kind in REGULAR and size >= minimum and (position + ahead + BLOCK) % ALIGN:
            prefix = padded(position, prefix, header)
            changed = True
        for pending in prefix:
            emit(*pending)
        prefix = []
        out.write(header)
        position += BLOCK
        remaining = blocks(size)
        while remaining:
            chunk = source.read(min(remaining, 1 << 20))
            if not chunk:
                raise SystemExit('align-tar.py: truncated archive')
            out.write(chunk)
            position += len(chunk)
            remaining -= len(chunk)
    # Two zero blocks end the archive, padded to the original record size
    # (the tender requires a block device of whole sectors).
    end = position + 2 * BLOCK
    end += -end % record
    out.write(b'\0' * (end - position))
    return changed


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__.split('\n\n')[0])
    path = sys.argv[1]
    minimum = int(sys.argv[2]) if len(sys.argv) == 3 else DEFAULT_MIN
    directory = os.path.dirname(os.path.abspath(path))
    with open(path, 'rb') as source, tempfile.NamedTemporaryFile(
            dir=directory, prefix='.align-', delete=False) as out:
        try:
            changed = rewrite(source, out, minimum)
            out.flush()
            if changed:
                os.chmod(out.name, os.stat(path).st_mode & 0o7777)
                os.replace(out.name, path)
            else:
                os.unlink(out.name)
        except BaseException:
            os.unlink(out.name)
            raise


if __name__ == '__main__':
    main()
