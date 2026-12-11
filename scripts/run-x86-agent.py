#!/usr/bin/env python3
"""Boot a built x86_64 agent image, optionally supplying arguments after --."""
import argparse
import io
import os
from pathlib import Path
import shutil
import sys
import tarfile
import tempfile


def launch_disk(base, stream, arguments):
    with base.open('rb') as original:
        shutil.copyfileobj(original, stream)
    config = 'etc/kykeon/argv'
    stream.seek(0)
    with tarfile.open(fileobj=stream, mode='r:') as archive:
        with archive.extractfile(config) as entry:
            binary = entry.read().split(b'\0', 1)[0]
    data = b'\0'.join([binary, *map(os.fsencode, arguments), b''])
    if len(arguments) >= 255 or len(data) > 32768:
        raise ValueError('agent arguments exceed guest launch limits')
    stream.seek(0)
    with tarfile.open(fileobj=stream, mode='a', format=tarfile.USTAR_FORMAT) as archive:
        entry = tarfile.TarInfo(config)
        entry.mode = 0o400
        entry.size = len(data)
        archive.addfile(entry, io.BytesIO(data))
    stream.seek(0, os.SEEK_END)
    stream.write(bytes(-stream.tell() % 4096))
    stream.flush()
    stream.seek(0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('disk', type=Path, help='root disk from build-x86-agent.py')
    parser.add_argument('--kernel', type=Path, help='offline agent-offline.hvt or network-enabled agent.hvt')
    parser.add_argument('--memory', type=int, default=2560, metavar='MiB')
    parser.add_argument('--tender', default=os.environ.get('AGORA_COMPUTE_HVT') or os.environ.get('KYKEON_HVT', 'solo5-hvt'))
    parser.add_argument('--net-fd', type=int, metavar='FD',
                        help='inherited Solo5 Ethernet descriptor for the service network')
    parser.add_argument('--service', action='append', metavar='IPv4:PORT', help='allowed network endpoint (supply the tender under a Solo5 network launcher)')
    options = sys.argv[1:]
    arguments = None
    if '--' in options:
        index = options.index('--')
        options, arguments = options[:index], options[index+1:]
    args = parser.parse_args(options)
    net_options = []
    if args.net_fd is not None:
        if not args.service or args.net_fd < 0:
            parser.error('--net-fd requires --service and an open descriptor')
        try:
            os.fstat(args.net_fd)
        except OSError as exc:
            parser.error(f'cannot inherit network descriptor {args.net_fd}: {exc}')
        net_options = [f'--net:service=@{args.net_fd}']
        os.set_inheritable(args.net_fd, True)
    kernel = args.kernel or args.disk.with_name('agent.hvt' if args.service else 'agent-offline.hvt')
    cmdline = ['agent-net', ','.join(args.service)] if args.service else ['agent']
    def boot(disk):
        os.execvp(args.tender, [args.tender, *net_options, f'--mem={args.memory}',
                                f'--block:rootfs={disk}', '--block-sector-size:rootfs=4096',
                                '--', str(kernel), *cmdline])

    if arguments is None:
        boot(args.disk)
    # Keep the disk alive exactly as long as the tender. An interrupted runner
    # has no child VM or named temporary root disk to clean up.
    with tempfile.TemporaryFile() as stream:
        launch_disk(args.disk, stream, arguments)
        fd = stream.fileno()
        os.set_inheritable(fd, True)
        path = f'/proc/{os.getpid()}/fd/{fd}' if sys.platform.startswith('linux') else f'/dev/fd/{fd}'
        boot(path)


if __name__ == '__main__':
    raise SystemExit(main())
