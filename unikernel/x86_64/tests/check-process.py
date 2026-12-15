"""Boot the fork/exec fixture on the same Solo5 virtio backend as the browser."""
import io
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tarfile
import tempfile

fixture = Path(__file__).with_name("fork-ipc.c")
image = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as directory:
    exe = Path(directory) / "fixture"
    subprocess.run([*shlex.split(os.environ.get("GUEST_CC", "cc")), "-nostdlib",
                    "-fPIE", "-pie", "-fno-stack-protector", "-Wl,--no-dynamic-linker",
                    "-Os", fixture, "-o", exe], check=True)
    disk = Path(directory) / "root.tar"
    with tarfile.open(disk, "w", format=tarfile.USTAR_FORMAT) as tar:
        for path in ("./", "./tmp/", "./opt/", "./opt/chromium/", "./dev/", "./usr/", "./usr/bin/", "./etc/", "./etc/kykeon/"):
            entry = tarfile.TarInfo(path)
            entry.type = tarfile.DIRTYPE
            entry.mode = 0o1777 if path == "./tmp/" else 0o755
            tar.addfile(entry)
        entry = tarfile.TarInfo("./tmp/staged.txt")
        entry.mode = 0o600
        entry.uid = entry.gid = 1000
        entry.size = 3
        tar.addfile(entry, io.BytesIO(b"abc"))
        for name, data in [("argv", b"/usr/bin/kykeon-terminal\0Terminal fixture\0"), ("env", b"")]:
            entry = tarfile.TarInfo("./etc/kykeon/" + name)
            entry.size = len(data)
            tar.addfile(entry, io.BytesIO(data))
        for path in ("./opt/chromium/chrome", "./child", "./usr/bin/kykeon-terminal"):
            tar.add(exe, arcname=path)
    for command in ("chrome-version", "agent"):
        result = subprocess.run(
            ["qemu-system-x86_64", "-machine", "pc,accel=tcg", "-cpu", "max",
             "-m", "96", "-display", "none", "-serial", "stdio", "-monitor", "none",
             "-no-reboot", "-nodefaults", "-kernel", image, "-append", command,
             "-drive", f"file={disk},format=raw,if=none,id=d,snapshot=on",
             "-device", "virtio-blk-pci,drive=d,disable-modern=on"],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, timeout=20, check=True)
        print(result.stdout, end="")
        if "solo5_exit(0)" not in result.stdout:
            sys.exit(1)
        if command == "chrome-version" and "x86_64 process, namespace, IPC and filesystem checks passed" not in result.stdout:
            sys.exit(1)
