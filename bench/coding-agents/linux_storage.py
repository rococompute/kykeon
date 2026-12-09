"""Sample per-turn disk allocation on Apple Container and a QEMU private overlay."""
import json
import re
import subprocess
import tempfile
import threading
import time
import uuid
from pathlib import Path

from common import AGENTS, FLAGS, ROOT, env, start_server
from compare_launch import measure
from compare_runtimes import DOCKER, docker_argv, docker_vm_pid
from cont import run_argv
from measure_storage import tree_usage
from microvm import BUILD, QEMU, STORE, argv as microvm_argv


def observe(agent, mode, temp, events):
    name = "kbench-" + uuid.uuid4().hex[:10]
    if mode == "docker":
        command = docker_argv(agent)
        index = command.index("--rm")
        command[index:index+1] = ["--name", name]
        try:
            measure(command, env(ROOT / "unikernel/dist/agent.hvt"), None, events,
                    resident_pid=docker_vm_pid(), status_marker=b"BENCH_AGENT_STATUS=0")
            info, = json.loads(subprocess.check_output([*DOCKER, "container", "inspect", "-s", name]))
            if info["State"]["ExitCode"] or info["SizeRw"] < 0:
                raise RuntimeError(f"missing Docker write accounting for {agent}")
            return dict(agent=agent, mode=mode, writable_bytes_before_removal=info["SizeRw"])
        finally:
            subprocess.run([*DOCKER, "container", "rm", "-v", name], check=True, stdout=subprocess.DEVNULL)
    if mode == "apple":
        directory = STORE / "containers" / name
        command, pattern = run_argv(agent, FLAGS[agent], 1, name=name), "com.apple.Virtualization.VirtualMachine"
    else:
        directory = temp / name
        directory.mkdir()
        overlay = directory / "overlay.qcow2"
        backing = json.loads((BUILD / "disks.json").read_text())[agent]
        subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "raw", "-b", backing, overlay], check=True)
        command, pattern = microvm_argv(agent), "^" + re.escape(str(QEMU)) + " "
        command[command.index("-drive") + 1] = f"if=none,id=root,format=qcow2,file={overlay}"
    peak = dict(logical=0, allocated=0, private=0)
    stop = threading.Event()
    failures = []

    def sample():
        try:
            while not stop.is_set():
                for key, value in tree_usage(directory).items():
                    peak[key] = max(peak[key], value)
                stop.wait(.01)
        except Exception as error:
            failures.append(error)

    thread = threading.Thread(target=sample)
    thread.start()
    try:
        measure(command, env(ROOT / "unikernel/dist/agent.hvt"), pattern, events,
                status_marker=b"BENCH_AGENT_STATUS=0" if mode == "microvm" else None)
    finally:
        stop.set()
        thread.join()
    if failures:
        raise failures[0]
    if mode == "microvm":
        overlay.unlink()  # QEMU's normal snapshot=on removes its overlay automatically.
    if mode == "apple":
        deadline = time.monotonic() + 10
        while directory.exists() and time.monotonic() < deadline:
            time.sleep(.02)
    if not peak["allocated"] or directory.exists() and any(directory.iterdir()):
        raise RuntimeError(f"disk creation/removal unverified for {mode} {agent}: {peak}, {directory.exists()=}")
    return dict(agent=agent, mode=mode, peak=peak, retained=tree_usage(directory))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        temp = Path(tmp)
        events = temp / "events"
        server = start_server(events)
        try:
            for agent in AGENTS:
                for mode in ("apple", "microvm", "docker"):
                    print(json.dumps(observe(agent, mode, temp, events)), flush=True)
        finally:
            server.terminate()
            server.wait()
