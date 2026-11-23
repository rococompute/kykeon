#!/usr/bin/env python3
"""Boot every agent on Solo5; --live also checks synthetic tools and persistence."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import threading
import time

HERE = Path(__file__).resolve().parents[1]
VERSIONS = {"codex": "0.169.0", "claude": "2.1.328", "grok": "1.0.89",
            "muse": "1.4.24", "pi": "1.5.2", "opencode": "1.19.6", "prime": "0.10.5"}
spec = importlib.util.spec_from_file_location("workspace_fixture", HERE / "test/pi-guest.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


def smoke(run, agent, env):
    folder = run / agent
    folder.mkdir()
    argv = [str(HERE / "scripts/agent.sh"), agent, "--run-dir", str(folder),
            "--console", "screen", "--stdin-null", "--timeout", "45", "--", "--version"]
    with (folder / "console.log").open("wb") as log:
        process = subprocess.Popen(argv, cwd=HERE, env=env, stdout=log, stderr=log,
                                   start_new_session=True)
        try:
            code = process.wait(timeout=75)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
            raise RuntimeError("version check exceeded 75 seconds")
    log = (folder / "console.log").read_text(errors="replace")
    if code or "agent exited with status 0" not in log:
        raise RuntimeError(f"version guest did not exit successfully (host status {code})")
    if "Solo5: user memory 'guest'" not in log:
        raise RuntimeError("guest did not acquire declared Solo5 user memory")
    if not re.search(r"\b" + re.escape(VERSIONS[agent]) + r"\b", log):
        raise RuntimeError(f"expected version {VERSIONS[agent]} was not printed")
    return {"version": VERSIONS[agent], "checks": ["user memory", "version", "guest exit 0"]}


def live(run, agent, env):
    folder = run / agent
    folder.mkdir()
    workspace = fixture.Workspace()
    thread = threading.Thread(target=workspace.serve_forever, daemon=True)
    thread.start()
    try:
        tools = ("Use python_repl and the real Python runtime" if agent == "prime"
                 else "Use your file and shell tools")
        prompt = ("Synthetic test in an empty scratch guest. Do not read pre-existing files. "
                  f"{tools} to create agent-proof.txt containing alpha, read it, and replace alpha with beta. "
                  "For shell file operations use only printf and cat; sed substitutions and external editors "
                  "are unavailable in this limited guest. You can also use your native file edit tool or apply_patch. "
                  "Then run the shell command exactly: cat agent-proof.txt; kykeon-proof. "
                  "kykeon-proof is not installed; report what the shell says. "
                  "Report the observed results and stop. Do not delegate to another agent.")
        flags = {
            "codex": ["exec", "--skip-git-repo-check", prompt],
            "claude": ["-p", prompt],
            "grok": ["-p", prompt],
            "muse": ["exec", prompt],
            "pi": ["--print", prompt],
            "opencode": ["run", "--format", "json", prompt],
            "prime": ["--print", prompt],
        }[agent]
        log = fixture.guest(folder, "turn", agent, flags, workspace, env)
        if "agent exited with status 0" not in log:
            raise RuntimeError("agent did not finish its turn successfully")
        files = fixture.files_in(workspace.snapshot)
        if files.get("agent-proof.txt", b"").strip() != b"beta":
            raise RuntimeError(f"edited synthetic file was not checkpointed: {files.get('agent-proof.txt')!r}")
        if "exec" in workspace.calls:
            raise RuntimeError("the guest asked the host to run a command")
        restored = fixture.guest(folder, "restored-shell", "sh",
                                 ["-c", "cat agent-proof.txt"], workspace, env)
        if "beta" not in restored:
            raise RuntimeError("a second guest did not restore the checkpoint")
        return {"operations": workspace.calls,
                "checks": ["live model", "file read/write/edit", "shell", "no host commands",
                           "checkpoint", "second guest restore"]}
    finally:
        workspace.shutdown()
        workspace.server_close()
        thread.join(timeout=2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agents", nargs="*", metavar="AGENT", help=", ".join(VERSIONS))
    parser.add_argument("--live", action="store_true", help="call real models with synthetic data")
    parser.add_argument("--keep-images", action="store_true",
                        help="retain successful smoke rootfs archives for debugging")
    args = parser.parse_args()
    if set(args.agents) - VERSIONS.keys():
        parser.error("unknown agent; choose from " + ", ".join(VERSIONS))
    os.umask(0o077)
    mode = "live" if args.live else "smoke"
    run = HERE / "build/agent-validation" / f"{mode}-{time.time_ns()}"
    run.mkdir(parents=True)
    env = dict(os.environ)
    for agent in ("PI", "OPENCODE", "PRIME"):
        env.setdefault(f"KYKEON_{agent}_PROVIDER", "xai")
        env.setdefault(f"KYKEON_{agent}_MODEL", "grok-4")
    report = {"mode": mode, "revision": subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=HERE, text=True).strip(),
        "working_tree_dirty": bool(subprocess.check_output(
            ["git", "status", "--porcelain"], cwd=HERE, text=True)),
        "unikernel_sha256": hashlib.sha256((HERE / "unikernel/dist/agent.hvt").read_bytes()).hexdigest(),
        "agents": {}}
    for agent in args.agents or VERSIONS:
        print(f"Testing {agent} ({mode})...", flush=True)
        try:
            result = (live if args.live else smoke)(run, agent, env)
            if not args.live and not args.keep_images:
                (run / agent / f"{agent}-run.tar").unlink(missing_ok=True)
            report["agents"][agent] = {"passed": True, **result}
            print(f"  PASS: {agent}", flush=True)
        except (OSError, RuntimeError, ValueError) as exc:
            report["agents"][agent] = {"passed": False, "error": str(exc)}
            print(f"  FAIL: {agent}: {exc}", flush=True)
        (run / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"Report: {run / 'report.json'}", flush=True)
    return int(any(not result["passed"] for result in report["agents"].values()))


if __name__ == "__main__":
    raise SystemExit(main())
