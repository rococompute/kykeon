#!/usr/bin/env python3
"""Serialize shared broker startup for concurrent, independently staged agents."""
import fcntl
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

build, program, port, subnet = sys.argv[1:]
build = Path(build)
tokens, pidfile = build / "broker.tokens", build / "broker.pid"
with (build / "broker.start.lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    try:
        pid = int(pidfile.read_text())
        command = subprocess.check_output(["ps", "-o", "command=", "-p", str(pid)], text=True)
        running = "auth-broker.py" in command
        if running and f"--tokens {tokens}" not in command:
            os.kill(pid, signal.SIGTERM)
            time.sleep(0.3)
            running = False
    except (OSError, ValueError, subprocess.CalledProcessError):
        running = False
    if not running:
        secrets = build / "secrets"
        secrets.mkdir(mode=0o700, exist_ok=True)
        secrets.chmod(0o700)
        with (build / "broker.log").open("ab") as log:
            process = subprocess.Popen(
                [sys.executable, program, "--listen", f"0.0.0.0:{port}",
                 "--tokens", str(tokens), "--secrets", str(secrets), "--subnet", subnet],
                stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)
        pidfile.write_text(str(process.pid) + "\n")
        time.sleep(0.5)
        if process.poll() is not None:
            raise SystemExit("Kykeon broker failed to start; inspect build/broker.log")
