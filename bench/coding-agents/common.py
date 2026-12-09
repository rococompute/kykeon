import os
import subprocess
import sys
import time
from pathlib import Path
BENCH = Path(__file__).resolve().parent
ROOT = BENCH.parents[1]
HOME_ = ROOT / "build/coding-agent-benchmark"
PORT = "18795"
PROMPT = "Run the benchmark steps with your shell tool."
FLAGS = {"codex": ["exec", "--skip-git-repo-check", PROMPT], "claude": ["-p", PROMPT], "grok": ["-p", PROMPT],
         "muse": ["exec", PROMPT], "pi": ["--print", PROMPT],
         "opencode": ["run", "--format", "json", PROMPT], "prime": ["--print", PROMPT]}
AGENTS = list(FLAGS)


def start_server(log, dump=None, steps=None):
    HOME_.mkdir(parents=True, exist_ok=True)
    argv = [sys.executable, str(BENCH / "auth-broker.py"), "--tokens", str(HOME_ / "broker.tokens"),
            "--steps", str(steps or BENCH / "steps.json"), "--log", str(log)]
    if dump:
        argv += ["--dump", str(dump)]
    p = subprocess.Popen(argv)
    time.sleep(0.5)
    if p.poll() is not None:
        raise SystemExit("fake server did not start")
    (HOME_ / "broker.pid").write_text(f"{p.pid}\n")
    return p


def env(image):
    e = dict(os.environ, BROKER_PORT=PORT, KYKEON_BROKER_HOME=str(HOME_), KYKEON_IMAGE=str(image))
    for a in ("PI", "OPENCODE", "PRIME"):
        e[f"KYKEON_{a}_PROVIDER"] = "anthropic"
    for k in list(e):  # use the local fixture for provider requests
        if k.endswith(("_API_KEY", "_OAUTH_TOKEN", "_AUTH_TOKEN")):
            del e[k]
    return e
