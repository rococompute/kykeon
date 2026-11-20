#!/usr/bin/env python3
"""Fetch/check/stage the pinned OpenCode Linux ARM64 guest profile."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import tarfile
import tempfile
import urllib.request

from linux_payload import elf_info, runtime_libraries

HERE = Path(__file__).resolve().parents[1]
VERSION = "1.19.6"
URL = f"https://github.com/anomalyco/opencode/releases/download/v{VERSION}/opencode-linux-arm64.tar.gz"
SHA256 = "5b68c1f4c5e75b4134e664cc8f36d634d64208d4fcfe5bcf3b48bab699c2dbac"
DEFAULT_PAYLOAD = HERE / "payloads/dl/opencode" / VERSION
# The Debian ARM64 runtime installer is shared; no Pi executable is required.
DEFAULT_RUNTIME = HERE / "payloads/dl/pi/runtime"
PROVIDERS = {
    "xai": ("/xai/v1", "grok-4"),
    "anthropic": ("/anthropic", "claude-sonnet-4-6"),
    "openai": ("/openai/v1", "gpt-5.4"),
}


def dependencies(payload, runtime):
    binary = payload / "opencode"
    if not binary.is_file() or elf_info(binary) is None:
        raise ValueError(f"no Linux ARM64 OpenCode executable at {binary}; run scripts/opencode-payload.py fetch")
    metadata = payload / "KYKEON-PAYLOAD.json"
    if not metadata.is_file() or json.loads(metadata.read_text()).get("version") != VERSION:
        raise ValueError(f"expected the pinned OpenCode {VERSION} payload manifest")
    return runtime_libraries(payload, runtime, "/opt/opencode")


def stage(payload, runtime, destination, base, token, provider, model):
    libs = dependencies(payload, runtime)
    if provider not in PROVIDERS:
        raise ValueError("KYKEON_OPENCODE_PROVIDER must be xai, anthropic or openai")
    route, default_model = PROVIDERS[provider]
    model = model or default_model
    shutil.copytree(payload, destination / "opt/opencode")
    for guest, source in libs.items():
        target = destination / guest.lstrip("/")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
    config = destination / "home/agent/.config/opencode"
    config.mkdir(parents=True, mode=0o700)
    # The pinned release accepts and migrates this documented v1 shape. Keep
    # session snapshots/LSP/formatters off: their host tools are not installed.
    data = {
        "shell": "/bin/sh", "model": f"{provider}/{model}", "small_model": f"{provider}/{model}",
        "permission": "allow", "snapshot": False, "autoupdate": False, "share": "disabled",
        "lsp": False, "formatter": False, "plugin": [], "mcp": {},
        "enabled_providers": [provider],
        "provider": {provider: {"options": {"baseURL": base.rstrip("/") + route, "apiKey": token},
                                "whitelist": [model],
                                "models": {model: {"name": model, "tool_call": True,
                                                   "limit": {"context": 128000, "output": 8192}}}}},
        "tools": {"task": False, "webfetch": False, "websearch": False, "codesearch": False},
    }
    target = config / "opencode.json"
    target.write_text(json.dumps(data, indent=2) + "\n")
    target.chmod(0o600)


def fetch(archive, destination):
    if destination.exists():
        raise ValueError(f"destination already exists: {destination}; choose --payload for another copy")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".opencode-fetch-", dir=destination.parent) as tmp:
        tmp = Path(tmp)
        if archive is None:
            archive = tmp / "opencode-linux-arm64.tar.gz"
            with urllib.request.urlopen(URL, timeout=60) as response, archive.open("wb") as output:
                shutil.copyfileobj(response, output)
        with archive.open("rb") as f:
            digest = hashlib.file_digest(f, "sha256").hexdigest()
        if digest != SHA256:
            raise ValueError(f"OpenCode {VERSION} archive checksum mismatch")
        source = tmp / "extracted"
        with tarfile.open(archive, "r:gz") as tar:
            members = tar.getmembers()
            if len(members) != 1 or members[0].name != "opencode" or not members[0].isfile():
                raise ValueError("unexpected OpenCode archive layout")
            tar.extractall(source, filter="data")
        if elf_info(source / "opencode") is None:
            raise ValueError("archive does not contain a Linux ARM64 executable")
        (source / "KYKEON-PAYLOAD.json").write_text(json.dumps({"version": VERSION, "url": URL, "sha256": digest}, indent=2) + "\n")
        source.rename(destination)
    print(f"OpenCode {VERSION} installed at {destination}; run scripts/opencode-payload.py check")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["fetch", "check", "stage"])
    parser.add_argument("--payload", type=Path, default=Path(os.environ.get("KYKEON_OPENCODE_PAYLOAD", DEFAULT_PAYLOAD)))
    parser.add_argument("--runtime", type=Path, default=Path(os.environ.get("KYKEON_OPENCODE_SYSROOT", DEFAULT_RUNTIME)))
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--destination", type=Path)
    parser.add_argument("--base", default="http://broker.internal:18790")
    args = parser.parse_args()
    try:
        provider = os.environ.get("KYKEON_OPENCODE_PROVIDER", "xai")
        if args.action != "fetch" and provider not in PROVIDERS:
            raise ValueError("KYKEON_OPENCODE_PROVIDER must be xai, anthropic or openai")
        if args.action == "fetch":
            fetch(args.archive, args.payload)
        elif args.action == "check":
            libs = dependencies(args.payload, args.runtime)
            print(f"OpenCode {VERSION}: ARM64 ELF found; {len(libs)} runtime libraries resolved (guest boot not checked)")
        else:
            if args.destination is None:
                parser.error("stage requires --destination")
            token = os.environ.get("KYKEON_OPENCODE_RUN_TOKEN", "")
            if not token.startswith("mat_"):
                raise ValueError("stage requires a per-run KYKEON_OPENCODE_RUN_TOKEN")
            stage(args.payload, args.runtime, args.destination, args.base, token,
                  provider, os.environ.get("KYKEON_OPENCODE_MODEL", ""))
    except (OSError, ValueError, struct.error, tarfile.TarError) as exc:
        parser.exit(2, f"opencode-payload: {exc}\n")


if __name__ == "__main__":
    main()
