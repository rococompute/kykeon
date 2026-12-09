"""Create the 4 KiB library variant of the measured graphical Chromium rootfs."""

import argparse
import csv
import hashlib
import os
from pathlib import Path
import shutil
import struct
import tarfile
import tempfile


def aligned_library(data, expected):
    if hashlib.sha256(data).hexdigest() != expected['original_sha256']:
        raise ValueError(f"Unexpected original contents for {expected['path']}")
    result = bytearray(data)
    headers = struct.unpack_from('<Q', data, 32)[0]
    size, count = struct.unpack_from('<HH', data, 54)
    for index in range(count):
        offset = headers + index * size
        segment = struct.unpack_from('<I', data, offset)[0]
        alignment = struct.unpack_from('<Q', data, offset + 48)[0]
        if segment == 1 and alignment == 65536:  # PT_LOAD
            struct.pack_into('<Q', result, offset + 48, 4096)
    if hashlib.sha256(result).hexdigest() != expected['aligned_sha256']:
        raise ValueError(f"Unexpected aligned contents for {expected['path']}")
    return result


def build(source, destination):
    if destination.exists():
        raise FileExistsError(destination)
    manifest = Path(__file__).with_name('graphical-library-alignment.csv')
    with manifest.open(newline='') as stream:
        expected = {entry['path']: entry for entry in csv.DictReader(stream)}
    seen = set()
    with tempfile.NamedTemporaryFile(dir=destination.parent) as temp:
        with source.open('rb') as stream:
            shutil.copyfileobj(stream, temp)
        temp.flush()
        with tarfile.open(temp.name, 'r:') as archive:
            for member in archive:
                name = member.name.removeprefix('./')
                if name not in expected:
                    continue
                if not member.isfile() or member.issparse() or name in seen:
                    raise ValueError(f'Unsupported archive member for {name}')
                data = archive.extractfile(member).read()
                temp.seek(member.offset_data)
                temp.write(aligned_library(data, expected[name]))
                seen.add(name)
        missing = expected.keys() - seen
        if missing:
            raise ValueError('Missing libraries: ' + ', '.join(sorted(missing)))
        temp.flush()
        os.link(temp.name, destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path, help='Original uncompressed fixture tar')
    parser.add_argument('destination', type=Path, help='New uncompressed fixture tar')
    args = parser.parse_args()
    build(args.source, args.destination)
