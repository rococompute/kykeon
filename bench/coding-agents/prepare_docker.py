"""Import and verify the benchmark OCI images in the dedicated Docker Engine."""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path
from common import AGENTS
from cont import image_tag
from compare_runtimes import DOCKER


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agents", nargs="*", metavar="AGENT", help="import the listed agents (default: all)")
    args = parser.parse_args()
    for agent in args.agents:
        if agent not in AGENTS:
            parser.error(f"unknown agent: {agent}")
    for agent in args.agents or AGENTS:
        tag = image_tag(agent)
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "image.tar"
            subprocess.run(["container", "image", "save", "-o", archive, tag], check=True)
            subprocess.run([*DOCKER, "load", "-i", archive], check=True)
        apple = json.loads(subprocess.check_output(["container", "image", "inspect", tag]))[0]
        subprocess.run([*DOCKER, "tag", apple["index"]["digest"], "kykeon-bench/" + agent + ":2"], check=True)
        docker = json.loads(subprocess.check_output([*DOCKER, "image", "inspect", "kykeon-bench/" + agent + ":2"]))[0]
        assert apple["variants"][0]["config"]["rootfs"]["diff_ids"] == docker["RootFS"]["Layers"], tag
    if subprocess.run([*DOCKER, "network", "inspect", "kykeon-bench"], stdout=subprocess.DEVNULL).returncode:
        subprocess.run([*DOCKER, "network", "create", "--internal", "--subnet", "192.168.64.0/24",
                        "--gateway", "192.168.64.1", "kykeon-bench"], check=True)


if __name__ == "__main__":
    main()
