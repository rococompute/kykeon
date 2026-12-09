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
            if fields[0] == b"exec":
                # the guest must never ask the host to run a command
                return [b"error", b"this backend runs no commands"]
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


def tool_calls(session):
    """The arguments of every tool call in a Pi session file (JSON lines)."""
    calls = []
    for line in session.decode().splitlines():
        content = (json.loads(line).get("message") or {}).get("content")
        if isinstance(content, list):
            calls += [c.get("arguments") for c in content if c.get("type") == "toolCall"]
    return calls


def home_check(run, workspace, env, args):
    """Run 1 writes a skill and a memory entry into Pi's home; run 2, a fresh
    VM restored from the checkpoint, must list the skill (loaded at startup,
    so it comes from the system prompt) and recall the memory."""
    home = "/home/agent/work/.pi-home"
    env = dict(env, KYKEON_PI_HOME=home)
    skill = "kykeon-" + secrets.token_hex(3)
    word = "word-" + secrets.token_hex(4)
    teach = (f"Synthetic test. Following the notes about your home, create a skill named {skill} "
             f"whose description is 'Say hello in the Kykeon test.' and whose body says to answer 'hello'. "
             f"Then record in your memory that the codeword is {word}. Report the two paths and stop.")
    guest(run, "teach", "pi", ["--print", teach], workspace, env)
    files = files_in(workspace.snapshot)
    if f".pi-home/skills/{skill}/SKILL.md" not in files:
        raise RuntimeError(f"no skill checkpointed: {sorted(files)}")
    if word.encode() not in files.get(".pi-home/MEMORY.md", b""):
        raise RuntimeError("the memory entry was not checkpointed")
    recall = ("Synthetic test. Read your memory. Then give one final answer of exactly two lines: "
              "SKILLS: followed by the exact names of every skill listed in your instructions, and "
              "CODEWORD: followed by the codeword your memory records. Stop.")
    log = guest(run, "recall", "pi", ["--print", recall], workspace, env)
    # --print shows only Pi's final message; search the screen, not the boot log echoing the prompt
    lines = log.split("----- screen (final) -----")[-1].splitlines()
    skills = next((l for l in lines if "SKILLS:" in l), "")
    codeword = next((l for l in lines if "CODEWORD:" in l), "")
    if skill not in skills:
        raise RuntimeError(f"the next run did not load the skill; see {run / 'recall/console.log'}")
    if word not in codeword:
        raise RuntimeError(f"the next run did not recall the memory; see {run / 'recall/console.log'}")
    final = files_in(workspace.snapshot)
    sessions = sorted(p for p in final if p.startswith(".pi-home/sessions/"))
    if not sessions:
        raise RuntimeError("no session saved in the home")
    for path in sessions:
        (run / "sessions").mkdir(exist_ok=True)
        (run / "sessions" / path.replace("/", "_")).write_bytes(final[path])
    # the recall run must have the skill from its startup prompt, not by looking
    if any("/skills" in json.dumps(args) for args in tool_calls(final[sessions[-1]])):
        raise RuntimeError("the next run looked for the skill instead of having it loaded")
    (run / "report.json").write_text(json.dumps({"passed": True, "provider": args.provider,
        "model": args.model, "skill": skill, "sessions": len(sessions),
        "checks": ["skill written and checkpointed", "memory written and checkpointed",
                   "skill loaded by the next run", "memory recalled by the next run", "sessions kept"]}, indent=2) + "\n")
    print(f"Pi home checks passed; report: {run / 'report.json'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="explicitly permit model calls for this synthetic test")
    parser.add_argument("--provider", choices=["anthropic", "openai", "xai", "chatgpt"], default="xai")
    parser.add_argument("--model", default="grok-code-fast-1")
    parser.add_argument("--home", action="store_true",
                        help="check instead that KYKEON_PI_HOME carries a skill and memory into the next run")
    args = parser.parse_args()
    if not args.live:
        parser.error("this test uses a real model; pass --live explicitly")
    run = HERE / "build/pi-validation" / ("workspace-" + str(time.time_ns()))
    run.mkdir(parents=True)
    env = dict(os.environ, KYKEON_PI_PROVIDER=args.provider, KYKEON_PI_MODEL=args.model)
    workspace = Workspace()
    thread = threading.Thread(target=workspace.serve_forever, daemon=True)
    thread.start()
    if args.home:
        try:
            home_check(run, workspace, env, args)
        finally:
            workspace.shutdown()
            workspace.server_close()
            thread.join(timeout=2)
        return
    try:
        prompt = ("Synthetic test in an empty scratch guest. Do not read any pre-existing files. "
                  "Use write to create pi-proof.txt containing alpha, then read only that file. "
                  "Use edit to replace alpha with beta. Use bash to execute exactly: "
                  "cat pi-proof.txt; kykeon-proof. kykeon-proof is not installed; report what the shell says. "
                  "Report the observed results and stop.")
        guest(run, "pi", "pi", ["--print", "--no-session", prompt], workspace, env)
        first = files_in(workspace.snapshot)
        if first.get("pi-proof.txt", b"").strip() != b"beta":
            raise RuntimeError("Pi did not checkpoint its edited synthetic file")
        if "exec" in workspace.calls:
            raise RuntimeError("the guest asked the host to run a command")
        log = guest(run, "restored-shell", "sh", ["-c", "cat pi-proof.txt"], workspace, env)
        if "beta" not in log:
            raise RuntimeError("a second guest did not restore the checkpointed files")
        (run / "report.json").write_text(json.dumps({"passed": True, "provider": args.provider,
            "model": args.model, "operations": workspace.calls,
            "checks": ["Pi read/write/edit/bash", "no host commands", "checkpoint", "second guest restore"]}, indent=2) + "\n")
        print(f"Pi guest checks passed; report: {run / 'report.json'}")
    finally:
        workspace.shutdown()
        workspace.server_close()
        thread.join(timeout=2)


if __name__ == "__main__":
    main()
