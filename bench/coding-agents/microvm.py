"""Boot one OCI benchmark root as a minimal Linux VM on QEMU/HVF."""
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from common import AGENTS, FLAGS, ROOT
from cont import agent_env, agent_argv, image_tag

BUILD = ROOT / "build/runtime-comparison"
STORE = Path.home() / "Library/Application Support/com.apple.container"
QEMU = Path(shutil.which("qemu-system-aarch64")).resolve()
KERNEL = STORE / "kernels/vmlinux-6.12.28-153"


def prepare():
    tree = BUILD / "initramfs"
    tree.mkdir(parents=True, exist_ok=True)
    subprocess.run(["zig", "cc", "-target", "aarch64-linux-musl", "-O2", "-static",
                    Path(__file__).with_name("microvm-init.c"), "-o", tree / "init"], check=True)
    disks = {}
    for agent in AGENTS:
        metadata = json.loads(subprocess.check_output(["container", "image", "inspect", image_tag(agent)]))[0]
        index = STORE / "content/blobs/sha256" / metadata["index"]["digest"].split(":")[1]
        manifest, = json.loads(index.read_text())["manifests"]
        disk = STORE / "snapshots" / manifest["digest"].split(":")[1] / "snapshot"
        if not disk.is_file():
            raise ValueError(f"missing prepared root disk for {agent}")
        disks[agent] = str(disk)
        write_initramfs(tree, BUILD / f"{agent}.cpio", agent)
    (BUILD / "disks.json").write_text(json.dumps(disks))


def guest_command(agent, overrides=()):
    args = ["env", *agent_env(agent, overrides), *agent_argv(agent, FLAGS[agent])]
    return 'jj git init --colocate && jj commit -m "kykeon: the workspace when this run began" && exec ' + shlex.join(args) + "\n"


def write_initramfs(tree, output, agent, overrides=()):
    (tree / "command").write_text(guest_command(agent, overrides))
    with output.open("wb") as out:
        subprocess.run(["cpio", "-o", "-H", "newc"], cwd=tree,
                       input=b"init\ncommand\n", stdout=out, check=True)


def variant_initramfs(directory, agent, overrides):
    # Preserve the init executable from the actual Linux control under test.
    tree = Path(tempfile.mkdtemp(prefix=f"initrd-{agent}-", dir=directory))
    with (BUILD / f"{agent}.cpio").open("rb") as archive:
        subprocess.run(["cpio", "-id", "init", "command"], cwd=tree, stdin=archive, check=True)
    if (tree / "command").read_text() != guest_command(agent):
        raise ValueError(f"prepared {agent} initramfs command differs from the benchmark profile")
    archive = tree / "variant.cpio"
    write_initramfs(tree, archive, agent, overrides)
    return archive


def argv(agent, initrd=None):
    disk = json.loads((BUILD / "disks.json").read_text())[agent]
    return [str(QEMU), "-nodefaults", "-machine", "virt,accel=hvf,gic-version=3", "-cpu", "host",
            "-smp", "1", "-m", "4096", "-kernel", str(KERNEL), "-initrd", str(initrd or BUILD / f"{agent}.cpio"),
            "-append", "console=ttyAMA0 panic=-1 rdinit=/init quiet", "-display", "none", "-serial", "stdio",
            "-no-reboot", "-drive", f"if=none,id=root,format=raw,snapshot=on,file={disk}",
            "-device", "virtio-blk-device,drive=root", "-netdev", "user,id=n,net=192.168.64.0/24,host=192.168.64.1",
            "-device", "virtio-net-device,netdev=n"]


if __name__ == "__main__":
    if sys.argv[1] == "prepare":
        prepare()
    else:
        command = argv(sys.argv[1])
        os.execv(command[0], command)
