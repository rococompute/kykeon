"""Build local Apple Container comparison images from each Kykeon agent profile."""
import argparse
import os
import shutil
import subprocess
import tarfile
import tempfile
from pathlib import Path

from cont import image_tag
from common import AGENTS, HOME_, ROOT, env, start_server


GLIBC = ("ld-linux", "libc.so", "libm.so", "libpthread", "libdl", "librt", "libutil",
         "libstdc++", "libgcc_s", "libz.so", "libcrypt.so")


def build(a, archive, ctx, tag=None):
    root = ctx / "rootfs"
    root.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive) as t:
        for m in t:
            name = m.name.removeprefix("./")
            if not m.isfile() or ".." in Path(name).parts or Path(name).is_absolute():
                continue
            base = name.rsplit("/", 1)[-1]
            if name.startswith("lib/"):
                if base.startswith(GLIBC):
                    continue
                name = "usr/" + name
            out = root / name
            out.parent.mkdir(parents=True, exist_ok=True)
            data = t.extractfile(m)
            with open(out, "wb") as f:
                shutil.copyfileobj(data, f)
            out.chmod(0o755 if m.mode & 0o100 or name.startswith("usr/bin/") else 0o644)
            if name.startswith("home/agent/") and out.stat().st_size < 1 << 20:
                b = out.read_bytes()
                if b"broker.internal" in b:
                    out.write_bytes(b.replace(b"broker.internal", b"192.168.64.1"))
    for d, _, _ in os.walk(root):
        os.chmod(d, 0o755)
    (ctx / "Dockerfile").write_text(
        "FROM debian:trixie-slim\n"
        "RUN useradd -u 1000 -m -d /home/agent agent\n"
        + ("COPY --chown=1000:1000 rootfs/usr /usr\n" if (root / "usr").exists() else "")
        + ("COPY --chown=1000:1000 rootfs/opt /opt\n" if (root / "opt").exists() else "")
        + "COPY --chown=1000:1000 rootfs/home/agent /home/agent\n"
        "RUN mkdir -p /home/agent/work /tmp && chown -R 1000:1000 /home/agent && chmod 1777 /tmp\n"
        "ENV HOME=/home/agent TERM=xterm-256color\nWORKDIR /home/agent/work\n")
    subprocess.run(["container", "build", "--progress", "plain", "-f", str(ctx / "Dockerfile"),
                    "-t", tag or image_tag(a), str(ctx)], cwd=ctx, check=True)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="override the output tag for a single agent")
    parser.add_argument("agents", nargs="*", default=AGENTS)
    args = parser.parse_args()
    if args.tag and len(args.agents) != 1:
        parser.error("--tag requires exactly one agent")
    os.umask(0o022)
    HOME_.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=HOME_) as directory:
        work = Path(directory)
        server = start_server(work / "fixture.log")
        try:
            for agent in args.agents:
                with tempfile.TemporaryDirectory(dir=work) as ctx:
                    subprocess.run([ROOT / "scripts/agent.sh", agent, "--run-dir", ctx,
                                    "--console", "quiet", "--stdin-null", "--", "--version"],
                                   env=env(ROOT / "unikernel/dist/agent.hvt"),
                                   stdin=subprocess.DEVNULL, check=True)
                    archive = Path(ctx) / f"{agent}-run.tar"
                    build(agent, archive, Path(ctx) / "context", args.tag)
        finally:
            server.terminate()
            server.wait()
