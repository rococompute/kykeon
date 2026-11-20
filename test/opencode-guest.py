#!/usr/bin/env python3
"""Opt-in OpenCode tools/checkpoint test: synthetic scratch data, real model."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import threading
import time

# Reuse the agent-neutral workspace protocol fixture; it offers one fixed
# synthetic action and never executes an arbitrary command on the host.
spec = importlib.util.spec_from_file_location("workspace_fixture", Path(__file__).with_name("pi-guest.py"))
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true")
    parser.add_argument("--provider", choices=["xai", "anthropic", "openai"], default="xai")
    parser.add_argument("--model", default="grok-4")
    args = parser.parse_args()
    if not args.live:
        parser.error("this test calls a real model; pass --live explicitly")
    run = fixture.HERE / "build/opencode-validation" / ("workspace-" + str(time.time_ns()))
    run.mkdir(parents=True)
    env = dict(os.environ, KYKEON_OPENCODE_PROVIDER=args.provider, KYKEON_OPENCODE_MODEL=args.model)
    workspace = fixture.Workspace()
    thread = threading.Thread(target=workspace.serve_forever, daemon=True)
    thread.start()
    try:
        prompt = ("Synthetic test in an empty scratch guest. Do not read any pre-existing files. "
                  "Use write to create opencode-proof.txt containing alpha, then read only that file. "
                  "Use edit to replace alpha with beta. Use bash to execute exactly: "
                  "cat opencode-proof.txt; kykeon-proof. Read only backend-marker.txt after that command. "
                  "Report the observed results and stop. Do not delegate to another agent.")
        fixture.guest(run, "opencode", "opencode",
                      ["--print-logs", "--log-level", "ERROR", "run", "--format", "json", prompt], workspace, env)
        first = fixture.files_in(workspace.snapshot)
        if first.get("opencode-proof.txt", b"").strip() != b"beta":
            raise RuntimeError("OpenCode did not checkpoint its edited synthetic file")
        if first.get("backend-marker.txt") != b"workspace-action-ok\n" or "exec" not in workspace.calls:
            raise RuntimeError("OpenCode did not complete the synthetic workspace action")
        log = fixture.guest(run, "restored-shell", "sh",
                            ["-c", "cat opencode-proof.txt; cat backend-marker.txt"], workspace, env)
        if "beta" not in log or "workspace-action-ok" not in log:
            raise RuntimeError("a second guest did not restore the checkpointed files")
        (run / "report.json").write_text(json.dumps({"passed": True, "provider": args.provider,
            "model": args.model, "operations": workspace.calls,
            "checks": ["OpenCode read/write/edit/bash", "workspace action", "checkpoint", "second guest restore"]}, indent=2) + "\n")
        print(f"OpenCode guest checks passed; report: {run / 'report.json'}")
    finally:
        workspace.shutdown()
        workspace.server_close()
        thread.join(timeout=2)


if __name__ == "__main__":
    main()
