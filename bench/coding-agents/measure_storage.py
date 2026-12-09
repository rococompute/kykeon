"""Measure warm Kykeon run-directory usage and the pinned OCI image backing."""
import argparse
import json
import re
import tempfile
import threading
from pathlib import Path

from common import AGENTS, FLAGS, ROOT, env, start_server
from compare_launch import measure
from microvm import BUILD, KERNEL, STORE
from storage_usage import file_usage


def tree_usage(directory):
    totals = dict(logical=0, allocated=0, private=0)
    for path in directory.rglob("*"):
        try:
            if path.is_symlink() or not path.is_file():
                continue
            usage = file_usage(path)
        except FileNotFoundError:
            continue
        for key in totals:
            totals[key] += usage[key]
    return totals


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--copies", type=int, default=1, help="keep this many separate workspaces per CLI")
    copies = parser.parse_args().copies
    if copies < 1:
        parser.error("--copies must be positive")
    tender = (ROOT / "build/local-solo5/tenders/hvt/solo5-hvt").resolve()
    image = ROOT / "unikernel/dist/agent.hvt"
    disks = json.loads((BUILD / "disks.json").read_text())
    blobs = STORE / "content/blobs/sha256"
    unique = set()
    with tempfile.TemporaryDirectory() as temp:
        events = Path(temp) / "events"
        server = start_server(events)
        try:
            for agent in AGENTS:
                disk = Path(disks[agent])
                manifest = json.loads((blobs / disk.parent.name).read_text())
                layers = {layer["digest"].split(":")[1] for layer in manifest["layers"]}
                unique.update(layers)
                prefix = ROOT / ("build/" + agent + "-archive/prefix.tar")
                cache = file_usage(prefix)
                with tempfile.TemporaryDirectory(dir=temp) as rundir:
                    for copy in range(1, copies + 1):
                        directory = Path(rundir) / str(copy)
                        directory.mkdir()
                        scratch = directory / "tmp"
                        scratch.mkdir()
                        peak = dict(logical=0, allocated=0, private=0)
                        stop = threading.Event()
                        errors = []

                        def sample():
                            try:
                                while not stop.is_set():
                                    usage = tree_usage(directory)
                                    for key in peak:
                                        peak[key] = max(peak[key], usage[key])
                                    stop.wait(.01)
                            except Exception as exc:
                                errors.append(exc)

                        worker = threading.Thread(target=sample)
                        worker.start()
                        try:
                            measure([ROOT/"scripts/agent.sh", agent, "--run-dir", directory, "--stdin-null",
                                     "--console", "screen", "--timeout", "100", "--", *FLAGS[agent]],
                                    dict(env(image), KYKEON_HVT=str(tender), TMPDIR=str(scratch)),
                                    "^"+re.escape(str(tender))+" ", events)
                        finally:
                            stop.set()
                            worker.join()
                        if errors:
                            raise errors[0]
                        retained = tree_usage(directory)
                        for key in peak:
                            peak[key] = max(peak[key], retained[key])
                        print(json.dumps(dict(agent=agent, copy=copy, retained_private_all=tree_usage(Path(rundir))["private"], cache_before=cache, run_dir_peak=peak,
                                              run_dir_retained=retained, cache_after=file_usage(prefix),
                                              oci_layer_bytes=sum((blobs/d).stat().st_size for d in layers),
                                              linux_root_snapshot=file_usage(disk),
                                              microvm_initramfs=file_usage(BUILD/f"{agent}.cpio"))), flush=True)
        finally:
            server.terminate()
            server.wait()
    print(json.dumps(dict(oci_unique_layer_bytes=sum((blobs/d).stat().st_size for d in unique),
                          kykeon_guest=file_usage(image), linux_kernel=file_usage(KERNEL))))


if __name__ == "__main__":
    main()
