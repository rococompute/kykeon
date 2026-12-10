"""Install the turn-end hook into one thread guest's staged configuration."""

import json
from pathlib import Path
import sys


def configure(stage, agent):
    command = "/usr/bin/thread stop-hook"
    home = stage / "home/agent"
    if agent == "codex":
        path = stage / "thread-etc/codex/config.toml"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text('[[hooks.Stop]]\n[[hooks.Stop.hooks]]\ntype = "command"\n'
                        f'command = "{command}"\n')
        return
    paths = {
        "claude": ".claude/settings.json",
        "grok": ".grok/hooks/agora-thread.json",
        "muse": ".config/muse/settings.json",
    }
    if agent in paths:
        path = home / paths[agent]
        path.parent.mkdir(parents=True, exist_ok=True)
        settings = json.loads(path.read_text()) if path.exists() else {}
        handlers = settings.setdefault("hooks", {}).setdefault("Stop", [])
        handlers.append({"hooks": [{"type": "command", "command": command}]})
        path.write_text(json.dumps(settings) + "\n")


if __name__ == "__main__":
    configure(Path(sys.argv[1]), sys.argv[2])
