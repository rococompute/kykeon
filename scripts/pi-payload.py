#!/usr/bin/env python3
"""Fetch/check/stage Pi's standalone Linux ARM64 distribution (no npm on host/guest)."""
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import struct
import tarfile

from linux_payload import stage_runtime_libraries, compress_install_file, elf_info, rooted_file, runtime_libraries

HERE = Path(__file__).resolve().parents[1]
VERSION = "1.5.2"
URL = f"https://github.com/earendil-works/pi/releases/download/v{VERSION}/pi-linux-arm64.tar.gz"
SHA256 = "42805cd5615952fcbbfc9c56b04f8feb84395134952e169a6cdc8d7676975666"
DEFAULT_PAYLOAD = HERE / "payloads/dl/pi" / VERSION
DEFAULT_RUNTIME = HERE / "payloads/dl/pi/runtime"
PROVIDERS = {
    "anthropic": ("/anthropic", "claude-sonnet-4-6"),
    "openai": ("/openai/v1", "gpt-5.4"),
    "xai": ("/xai/v1", "grok-4"),
    # the host's ChatGPT subscription (the route codex uses), through Pi's
    # own ChatGPT provider; its run token is JWT-shaped (scripts/agent.sh)
    "chatgpt": ("/chatgpt", "gpt-6.1-sol"),
}
# Pi's name for a provider, where it differs from the broker route's
PI_NAMES = {"chatgpt": "openai-codex"}
CHOICES = "KYKEON_PI_PROVIDER must be anthropic, openai, xai or chatgpt"


def dependencies(payload, runtime, elf_inventory=None):
    if not (payload / "pi").is_file() or elf_info(payload / "pi") is None:
        raise ValueError(f"no Linux ARM64 Pi executable at {payload / 'pi'}; run scripts/pi-payload.py fetch")
    metadata = payload / "package.json"
    if not metadata.is_file() or json.loads(metadata.read_text()).get("version") != VERSION:
        raise ValueError(f"expected the complete Pi {VERSION} distribution (including package.json)")
    for asset in ("photon_rs_bg.wasm", "theme", "assets", "native/linux/prebuilds/linux-arm64"):
        if not (payload / asset).exists():
            raise ValueError(f"incomplete Pi distribution: missing {asset}")
    index = HERE / "build/pi-archive/elf-index.json" if elf_inventory is not None else None
    return runtime_libraries(payload, runtime, "/opt/pi", elf_index=index, elf_inventory=elf_inventory)


HOME_NOTE = """\
## Your home: {home}

{home} is yours, and it is kept between runs. Everything else in this machine
outside the workspace is gone when it stops, and you start the next run with
no memory of this one except what you leave here.

- **Memory: {home}/MEMORY.md.** Read it before you start work. Before you
  finish, record what the next run should know: facts about this project,
  the operator's preferences, what worked, mistakes not to repeat. Keep it
  short and current; rewrite entries rather than piling them up.
- **Skills: {home}/skills/NAME/SKILL.md**, in the Agent Skills format
  (frontmatter `name` and `description`, then instructions; scripts and
  references beside it). When you work out a procedure worth repeating,
  write it down as a skill. Skills load when a run starts, so one you add
  now is available from the next run; in this one, read its file.
- **Prompt templates: {home}/prompts/NAME.md**, available as /NAME.
- **Sessions** are saved in {home}/sessions.

Improve these as you go: fix a skill that misled you, drop memory that turned
out wrong. Keep them free of secrets.
"""


def stage(payload, runtime, destination, base, token, provider, model, link_payload=False,
          runtime_manifest=None, elf_inventory=None, home=""):
    # Check everything before copying or writing the per-run capability.
    if provider not in PROVIDERS:
        raise ValueError(CHOICES)
    libs = dependencies(payload, runtime, elf_inventory)
    route, default_model = PROVIDERS[provider]
    name = PI_NAMES.get(provider, provider)
    target = destination / "opt/pi"
    if link_payload:
        target.parent.mkdir(parents=True)
        target.symlink_to(payload.resolve(), target_is_directory=True)
    else:
        shutil.copytree(payload, target)
    stage_runtime_libraries(libs, destination, runtime_manifest)
    config = destination / "home/agent/.pi/agent"
    config.mkdir(parents=True, mode=0o700)
    settings = {"defaultProvider": name, "defaultModel": model or default_model,
                "shellPath": "/bin/sh", "transport": "sse", "cacheWarming": "off",
                "quietStartup": True, "enableInstallTelemetry": False}
    for name, value in {
        "models.json": {"providers": {name: {"baseUrl": base.rstrip("/") + route, "apiKey": token}}},
        "settings.json": settings,
    }.items():
        target = config / name
        target.write_text(json.dumps(value, indent=2) + "\n")
        target.chmod(0o600)
    if home:
        # Pi appends <agent-dir>/APPEND_SYSTEM.md to its system prompt.
        (config / "APPEND_SYSTEM.md").write_text(HOME_NOTE.format(home=home))


def fetch(archive, destination):
    import hashlib
    import tempfile
    import urllib.request

    if destination.exists():
        raise ValueError(f"destination already exists: {destination}; check it or choose --payload")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".pi-fetch-", dir=destination.parent) as tmp:
        tmp = Path(tmp)
        if archive is None:
            archive = tmp / "pi-linux-arm64.tar.gz"
            with urllib.request.urlopen(URL, timeout=60) as response, archive.open("wb") as output:
                shutil.copyfileobj(response, output)
        with archive.open("rb") as f:
            digest = hashlib.file_digest(f, "sha256").hexdigest()
        if digest != SHA256:
            raise ValueError(f"Pi {VERSION} archive checksum mismatch")
        extracted = tmp / "extracted"
        with tarfile.open(archive, "r:gz") as tar:
            # The upstream release has regular files/dirs under a single pi/ root.
            for member in tar.getmembers():
                path = PurePosixPath(member.name)
                if (path.is_absolute() or ".." in path.parts or not path.parts or path.parts[0] != "pi"
                        or not (member.isfile() or member.isdir())):
                    raise ValueError(f"unexpected Pi archive member: {member.name}")
            tar.extractall(extracted, filter="data")
        source = extracted / "pi"
        if elf_info(source / "pi") is None or json.loads((source / "package.json").read_text()).get("version") != VERSION:
            raise ValueError("archive does not contain the expected Pi release")
        (source / "KYKEON-PAYLOAD.json").write_text(json.dumps({"version": VERSION, "url": URL, "sha256": digest}, indent=2) + "\n")
        # Recolour the built-in dark theme to Everforest Dark Soft (the same
        # palette as c12 and the site), so `theme: dark` matches the stack.
        overlay = HERE / "scripts" / "everforest-dark.json"
        if overlay.is_file():
            shutil.copyfile(overlay, source / "theme" / "dark.json")
        compress_install_file(source / "pi")
        source.rename(destination)
    print(f"Pi {VERSION} installed at {destination}; run scripts/pi-payload.py check")


def stage_for_run(payload, runtime, destination, base, link_payload, runtime_manifest, elf_inventory=None):
    token = os.environ.get("KYKEON_PI_RUN_TOKEN", "")
    # the capability is the mat_ part (a JWT's signature for chatgpt)
    if not token.rsplit(".", 1)[-1].startswith("mat_"):
        raise ValueError("stage requires a per-run KYKEON_PI_RUN_TOKEN")
    stage(payload, runtime, destination, base, token,
          os.environ.get("KYKEON_PI_PROVIDER", "anthropic"), os.environ.get("KYKEON_PI_MODEL", ""),
          link_payload, runtime_manifest, elf_inventory, os.environ.get("KYKEON_PI_HOME", ""))


def main(argv=None, *, elf_inventory=None):
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime-manifest", type=Path, help="write library layers for the archive packer")
    parser.add_argument("action", choices=["fetch", "check", "stage"])
    parser.add_argument("--payload", type=Path, default=Path(os.environ.get("KYKEON_PI_PAYLOAD", DEFAULT_PAYLOAD)))
    parser.add_argument("--runtime", type=Path, default=Path(os.environ.get("KYKEON_PI_SYSROOT", DEFAULT_RUNTIME)))
    parser.add_argument("--archive", type=Path, help="use an already downloaded, checksum-verified release archive")
    parser.add_argument("--destination", type=Path)
    parser.add_argument("--link-payload", action="store_true", help="link the distribution for the rootfs packer")
    parser.add_argument("--base", default="http://broker.internal:18790")
    args = parser.parse_args(argv)
    try:
        if args.action != "fetch" and os.environ.get("KYKEON_PI_PROVIDER", "anthropic") not in PROVIDERS:
            raise ValueError(CHOICES)
        if args.action == "fetch":
            fetch(args.archive, args.payload)
        elif args.action == "check":
            libs = dependencies(args.payload, args.runtime)
            print(f"Pi {VERSION}: ARM64 ELF and assets found; {len(libs)} runtime libraries resolved (guest boot not checked)")
        else:
            if args.destination is None:
                parser.error("stage requires --destination")
            stage_for_run(args.payload, args.runtime, args.destination, args.base,
                          args.link_payload, args.runtime_manifest, elf_inventory)
    except (OSError, ValueError, struct.error, tarfile.TarError) as exc:
        parser.exit(2, f"pi-payload: {exc}\n")


if __name__ == "__main__":
    main()
