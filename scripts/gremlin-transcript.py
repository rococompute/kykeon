"""Collect framed Gremlin events from this launch's console into its participant journal."""
import json
import os
from pathlib import Path
import re
import sys
import time

PREFIX = b"GREMLIN_EVENT "
KINDS = {"thinking", "command", "result", "compacting", "compacted", "submit", "error", "rejected", "activity"}
LIMIT = 512 * 1024


def record(path, line, secrets=()):
    if not line.startswith(PREFIX):
        return False
    try:
        event = json.loads(line[len(PREFIX):])
    except (ValueError, UnicodeError):
        return False
    if not isinstance(event, dict) or not isinstance(event.get("kind"), str):
        return False
    if event["kind"] not in KINDS or not isinstance(event.get("text"), str):
        return False
    text = event["text"][:16384]
    for secret in secrets:
        text = text.replace(secret, "[credential]")
    text = re.sub(r"(?i)\bBearer\s+[^\s\"']+|\bmat_[a-f0-9]{48}\b", "[credential]", text)
    data = json.dumps(dict(kind=event["kind"], text=text, time=time.time_ns() // 1_000_000)).encode() + b"\n"
    try:
        if path.exists() and path.stat().st_size + len(data) > LIMIT:
            path.replace(path.with_suffix(".previous"))
        with path.open("ab") as stream:
            stream.write(data)
    except OSError:
        pass  # An unavailable observer must not terminate the guest.
    return True


if __name__ == "__main__":
    os.umask(0o077)
    path = Path(sys.argv[1])
    secrets = []
    for filename in sys.argv[2:]:
        try:
            token = Path(filename).read_text().strip()
            if token:
                secrets.append(token)
        except OSError:
            pass
    screen_dump = False
    while line := sys.stdin.buffer.readline(128 * 1024):
        if line.strip() == b"----- screen (final) -----":
            screen_dump = True
        elif line.strip() == b"----- end of screen -----":
            screen_dump = False
        if screen_dump or not record(path, line, secrets):
            sys.stdout.buffer.write(line)
            sys.stdout.buffer.flush()
