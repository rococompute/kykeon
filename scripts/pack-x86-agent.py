#!/usr/bin/env python3
"""Write an x86_64 Kykeon USTAR root disk from a staged guest filesystem."""
import argparse
import io
import os
from pathlib import Path, PurePosixPath
import tarfile
import tempfile


def pack(root, output, argv, env):
    executable = PurePosixPath(argv[0])
    if not executable.is_absolute() or '..' in executable.parts:
        raise ValueError('agent executable must have an absolute guest path')
    with (root / executable.relative_to('/')).open('rb') as stream:
        header = stream.read(20)
    if header[:6] != b'\x7fELF\x02\x01' or header[18:20] != b'\x3e\x00':
        raise ValueError(f'{executable} must be an x86_64 Linux ELF')
    vectors = {}
    for name, values in [('argv', argv), ('env', env)]:
        data = b''.join(os.fsencode(s) + b'\0' for s in values)
        if len(values) > 255 or len(data) > 32768:
            raise ValueError(f'{name} exceeds guest launch limits')
        vectors['etc/kykeon/' + name] = data
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.resolve().is_relative_to(root.resolve()):
        raise ValueError('output must be outside the staged filesystem')
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        staged = Path(temp.name)
    try:
        with tarfile.open(staged, 'w', format=tarfile.USTAR_FORMAT) as archive:
            root_entry = tarfile.TarInfo('./')
            root_entry.type = tarfile.DIRTYPE
            root_entry.mode = 0o755
            archive.addfile(root_entry)
            for entry in sorted(root.rglob('*')):
                name = entry.relative_to(root).as_posix()
                if name in vectors:
                    raise ValueError(f'staged filesystem already supplies {name}')
                info = archive.gettarinfo(str(entry), name)
                if not (info.isfile() or info.isdir() or info.issym() or info.islnk()):
                    raise ValueError(f'unsupported root disk entry: {name}')
                info.uid = info.gid = 1000 if name == 'home/agent' or name.startswith('home/agent/') else 0
                info.uname = info.gname = ''
                if name == 'tmp':
                    info.mode = 0o1777
                if info.islnk():
                    info.type = tarfile.REGTYPE
                    info.size = entry.stat().st_size
                    info.linkname = ''
                if info.isfile():
                    with entry.open('rb') as stream:
                        archive.addfile(info, stream)
                else:
                    archive.addfile(info)
            for path, data in vectors.items():
                info = tarfile.TarInfo(path)
                info.mode = 0o400
                info.size = len(data)
                archive.addfile(info, io.BytesIO(data))
        with staged.open('ab') as stream:
            stream.write(bytes(-stream.tell() % 4096))
        staged.replace(output)
    finally:
        staged.unlink(missing_ok=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--env', action='append', default=[])
    parser.add_argument('argv', nargs='+')
    args = parser.parse_args()
    pack(args.root, args.output, args.argv, args.env)
