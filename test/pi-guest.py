#!/usr/bin/env python3
"""Opt-in real Pi tool/persistence test with synthetic data only (uses a model)."""
import argparse
import json
import os
from pathlib import Path, PurePosixPath
import secrets
import signal
import socketserver
import struct
import subprocess
import threading
import time

HERE = Path(__file__).resolve().parents[1]
LIMIT = 64 * 1024 * 1024


def encode(fields):
    return struct.pack(">I", len(fields)) + b"".join(struct.pack(">I", len(f)) + f for f in fields)


def decode(blob):
    if len(blob) < 4:
        raise ValueError("short field frame")
    count = struct.unpack_from(">I", blob)[0]
    if count > 32768:
        raise ValueError("too many fields")
    pos, fields = 4, []
    for _ in range(count):
        if pos + 4 > len(blob):
            raise ValueError("short field length")
        size = struct.unpack_from(">I", blob, pos)[0]
        pos += 4
        if pos + size > len(blob):
            raise ValueError("short field")
        fields.append(blob[pos:pos + size])
        pos += size
    if pos != len(blob):
        raise ValueError("trailing fields")
    return fields


def read_exact(sock, count):
    result = bytearray()
    while len(result) < count:
        chunk = sock.recv(count - len(result))
        if not chunk:
            raise ValueError("short workspace request")
        result.extend(chunk)
    return bytes(result)


def files_in(snapshot):
    fields = decode(snapshot)
    if not fields or fields[0] != b"workspace-v1" or (len(fields) - 1) % 4:
        raise ValueError("invalid workspace snapshot")
    files = {}
    for i in range(1, len(fields), 4):
        path, mode, kind, data = fields[i:i + 4]
        name = PurePosixPath(path.decode())
        if name.is_absolute() or ".." in name.parts:
            raise ValueError("unsafe workspace snapshot path")
        if kind == b"file":
            files[str(name)] = data
    return files


class Workspace(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(self):
        self.token = secrets.token_hex(32).encode()
        self.snapshot = encode([b"workspace-v1"])
        self.calls = []
        self.lock = threading.Lock()
        super().__init__(("0.0.0.0", 0), Request)

    def dispatch(self, fields):
        if len(fields) < 2 or fields[1] != self.token:
            return [b"error", b"bad test capability"]
        with self.lock:
            self.calls.append(fields[0].decode())
            if fields[0] == b"fetch" and len(fields) == 2:
                return [b"ok", self.snapshot]
            if fields[0] == b"checkpoint" and len(fields) == 3:
                files_in(fields[2])
                self.snapshot = fields[2]
                return [b"ok", str(len(self.calls)).encode()]
            if fields[0] == b"exec" and len(fields) >= 6:
                files_in(fields[3])
                self.snapshot = fields[3]
                if fields[5:] != [b"kykeon-proof"]:
                    return [b"ok", b"127", b"", b"only the synthetic kykeon-proof action exists\n", self.snapshot]
                entries = decode(self.snapshot)
                entries.extend([b"backend-marker.txt", b"420", b"file", b"workspace-action-ok\n"])
                self.snapshot = encode(entries)
                return [b"ok", b"0", b"workspace-action-ok\n", b"", self.snapshot]
            return [b"error", b"unexpected test operation"]


class Request(socketserver.BaseRequestHandler):
    def handle(self):
        self.request.settimeout(30)
        try:
            size = struct.unpack(">I", read_exact(self.request, 4))[0]
            if size > LIMIT:
                raise ValueError("workspace frame too large")
            reply = self.server.dispatch(decode(read_exact(self.request, size)))
        except (OSError, ValueError) as exc:
            reply = [b"error", str(exc).encode()]
        blob = encode(reply)
        self.request.sendall(struct.pack(">I", len(blob)) + blob)


def guest(run, label, harness, flags, workspace, env):
    folder = run / label
    folder.mkdir()
    gateway = env.get("KYKEON_GATEWAY", "192.168.105.1")
    argv = [str(HERE / "scripts/agent.sh"), harness, "--run-dir", str(folder),
            "--console", "screen", "--stdin-null", "--timeout", "180",
            "--workspace-backend", f"{gateway}:{workspace.server_address[1]}",
            "--workspace-token", workspace.token.decode(), "--"] + flags
    with (folder / "console.log").open("wb") as log:
        process = subprocess.Popen(argv, cwd=HERE, env=env, stdout=log, stderr=log, start_new_session=True)
        try:
            code = process.wait(timeout=210)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
            raise RuntimeError(f"{label} exceeded the host timeout; see {folder / 'console.log'}")
    if code:
        raise RuntimeError(f"{label} exited {code}; see {folder / 'console.log'}")
    return (folder / "console.log").read_text(errors="replace")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="explicitly permit model calls for this synthetic test")
    parser.add_argument("--provider", choices=["anthropic", "openai", "xai"], default="xai")
    parser.add_argument("--model", default="grok-code-fast-1")
    args = parser.parse_args()
    if not args.live:
        parser.error("this test uses a real model; pass --live explicitly")
    run = HERE / "build/pi-validation" / ("workspace-" + str(time.time_ns()))
    run.mkdir(parents=True)
    env = dict(os.environ, KYKEON_PI_PROVIDER=args.provider, KYKEON_PI_MODEL=args.model)
    workspace = Workspace()
    thread = threading.Thread(target=workspace.serve_forever, daemon=True)
    thread.start()
    try:
        prompt = ("Synthetic test in an empty scratch guest. Do not read any pre-existing files. "
                  "Use write to create pi-proof.txt containing alpha, then read only that file. "
                  "Use edit to replace alpha with beta. Use bash to execute exactly: "
                  "cat pi-proof.txt; kykeon-proof. Read only backend-marker.txt after that command. "
                  "Report the observed results and stop.")
        guest(run, "pi", "pi", ["--print", "--no-session", prompt], workspace, env)
        first = files_in(workspace.snapshot)
        if first.get("pi-proof.txt", b"").strip() != b"beta":
            raise RuntimeError("Pi did not checkpoint its edited synthetic file")
        if first.get("backend-marker.txt") != b"workspace-action-ok\n" or "exec" not in workspace.calls:
            raise RuntimeError("Pi did not complete the synthetic workspace action")
        log = guest(run, "restored-shell", "sh", ["-c", "cat pi-proof.txt; cat backend-marker.txt"], workspace, env)
        if "beta" not in log or "workspace-action-ok" not in log:
            raise RuntimeError("a second guest did not restore the checkpointed files")
        (run / "report.json").write_text(json.dumps({"passed": True, "provider": args.provider,
            "model": args.model, "operations": workspace.calls,
            "checks": ["Pi read/write/edit/bash", "workspace action", "checkpoint", "second guest restore"]}, indent=2) + "\n")
        print(f"Pi guest checks passed; report: {run / 'report.json'}")
    finally:
        workspace.shutdown()
        workspace.server_close()
        thread.join(timeout=2)


if __name__ == "__main__":
    main()
