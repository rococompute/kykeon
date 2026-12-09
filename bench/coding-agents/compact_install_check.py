"""Build and boot seven agents from an isolated APFS installation with compressed inputs."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

import common
import compare_runtimes
from storage_usage import file_usage

BENCH = common.BENCH
SOURCE = common.ROOT
sys.path.insert(0, str(SOURCE / "scripts"))
from linux_payload import compress_install_file


def emit(**row):
    print(json.dumps(row), flush=True)


def inventory(directory):
    seen = set()
    size = 0
    for path in directory.rglob("*"):
        if path.is_symlink() or not path.is_file():
            continue
        info = path.stat()
        identity = (info.st_dev, info.st_ino)
        if identity not in seen:
            size += info.st_blocks * 512
            seen.add(identity)
    return size


def main():
    groups = [json.loads(line) for line in (BENCH / "shell-byte-code-inputs.jsonl").read_text().splitlines()]
    executables = [json.loads(line) for line in (BENCH / "source-compression.jsonl").read_text().splitlines()]
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp).resolve()
        inputs = root / "payloads/dl"
        build = root / "build"
        build.mkdir()
        subprocess.run(["cp", "-cRp", SOURCE / "scripts", root / "scripts"], check=True)
        (root / "broker").symlink_to(SOURCE / "broker")
        (root / "unikernel").symlink_to(SOURCE / "unikernel")
        (build / "local-solo5").symlink_to(SOURCE / "build/local-solo5")
        for group in groups:
            for name in group["inputs"]:
                path = inputs / name
                path.parent.mkdir(parents=True, exist_ok=True)
                subprocess.run(["cp", "-cRp", SOURCE / "payloads/dl" / name, path], check=True)
        before = inventory(inputs)
        for record in executables:
            path = inputs / record["file"]
            original = file_usage(path)
            compress_install_file(path)
            with path.open("rb") as f:
                digest = hashlib.file_digest(f, "sha256").hexdigest()
            if digest != record["sha256"]:
                raise ValueError(f"unexpected digest for {record['file']}")
            emit(file=record["file"], before=original, after=file_usage(path), sha256=digest)
        after = inventory(inputs)
        cache_bytes = 0
        compare_runtimes.ROOT = root
        common.HOME_ = build / "broker-fixture"
        for agent in common.AGENTS:
            flags = []
            if agent in ("opencode", "pi"):
                flags += ["--env", "BUN_JSC_useConcurrentGC=false", "--env", "BUN_JSC_useConcurrentJIT=false"]
            if agent == "pi":
                flags += ["--env", "BUN_JSC_thresholdForOptimizeAfterWarmUp=8000"]
            sys.argv = ["compare_runtimes", "--modes", "kykeon", "-n", "1", "--cycles", "4", *flags, agent]
            compare_runtimes.main()
            cache = build / (agent + "-archive")
            with tarfile.open(cache / "prefix.tar") as candidate, tarfile.open(
                    SOURCE / "build" / cache.name / "prefix.tar") as reference:
                def members(archive):
                    return [(m.name, m.type, m.size, m.linkname) for m in archive]
                if members(candidate) != members(reference):
                    raise ValueError(f"{agent} cached prefix contents differ from release")
            size = file_usage(cache / "prefix.tar")["allocated"]
            emit(agent=agent, cached_prefix_allocated=size)
            cache_bytes += size
            shutil.rmtree(cache)
        kernel = file_usage(root / "unikernel/dist/agent.hvt")["allocated"]
        emit(input_allocated_before=before, input_allocated_after=after, cached_prefixes=cache_bytes,
             kernel_allocated=kernel, total_allocated=after + cache_bytes + kernel)


if __name__ == "__main__":
    main()
