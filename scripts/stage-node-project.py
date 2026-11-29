#!/usr/bin/env python3
"""Stage a pinned Node runtime and prepared dependencies outside the workspace."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tempfile

from linux_payload import elf_info, runtime_libraries

HERE = Path(__file__).resolve().parent
NODE = "/opt/kykeon/node/bin/node"
MODULES = "/home/agent/node_modules"


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def wrapper(path, launcher):
    if path.is_symlink():
        path.unlink()
    shutil.copy2(launcher, path)
    path.chmod(0o755)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("toolchain", type=Path)
    parser.add_argument("dependencies", type=Path, help="directory installed from its package-lock.json")
    parser.add_argument("sysroot", type=Path)
    parser.add_argument("destination", type=Path, help="new directory containing rootfs and integrity records")
    parser.add_argument("--launcher", type=Path, required=True, help="compiled Linux ARM64 node-project-launcher.c")
    args = parser.parse_args()
    if elf_info(args.launcher) is None:
        raise ValueError("Node tool launcher must be a Linux ARM64 ELF")
    with args.launcher.open("rb") as executable:
        executable.seek(16)
        if int.from_bytes(executable.read(2), "little") != 3:
            raise ValueError("Node tool launcher must be a PIE (build with -fPIE -pie)")
    manifest = HERE / "typescript-toolchain.json"
    if digest(args.toolchain / manifest.name) != digest(manifest):
        raise ValueError("toolchain manifest does not match the pinned distribution")
    spec = json.loads(manifest.read_text())["node"]
    distribution = args.toolchain / "node" / spec["archiveRoot"]
    if digest(distribution / spec["entrypoint"]) != spec["entrypointSha256"]:
        raise ValueError("Node executable checksum mismatch")
    if args.destination.exists():
        raise ValueError("destination already exists")
    args.destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.destination.parent) as temporary:
        output = Path(temporary) / "payload"
        root = output / "rootfs"
        node = root / "opt/kykeon/node"
        node.parent.mkdir(parents=True)
        shutil.copytree(distribution, node, symlinks=True)
        modules = root / MODULES.lstrip("/")
        shutil.copytree(args.dependencies / "node_modules", modules, symlinks=True)
        binary = root / "usr/bin"
        binary.mkdir(parents=True)
        (binary / "node").symlink_to(NODE)
        for name in ("npm", "npx", "next", "tsc", "tsserver"):
            wrapper(binary / name, args.launcher)
            if (modules / ".bin" / name).exists():
                wrapper(modules / ".bin" / name, args.launcher)
        libraries = runtime_libraries(node, args.sysroot.resolve(), "/opt/kykeon/node")
        libraries.update(runtime_libraries(modules, args.sysroot.resolve(), MODULES))
        libraries.update(runtime_libraries(binary, args.sysroot.resolve(), "/usr/bin"))
        for path, source in libraries.items():
            target = root / path.lstrip("/")
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
        files = {}
        for path in sorted(root.rglob("*")):
            name = "/" + path.relative_to(root).as_posix()
            if path.is_symlink():
                files[name] = {"symlink": str(path.readlink())}
            elif path.is_file():
                files[name] = {"sha256": digest(path)}
        (output / "files.json").write_text(json.dumps(files, indent=2) + "\n")
        (output / "manifest.json").write_text(json.dumps({
            "node": spec["version"], "npm": spec["npmVersion"],
            "toolchain_manifest_sha256": digest(manifest),
            "package_lock_sha256": digest(args.dependencies / "package-lock.json"),
            "files_manifest_sha256": digest(output / "files.json"),
            "workspace_dependencies": MODULES,
        }, indent=2) + "\n")
        output.rename(args.destination)
    print(args.destination)


if __name__ == "__main__":
    main()
