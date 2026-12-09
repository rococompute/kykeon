"""Compare production brokers on verified Kykeon tool calls through a local TLS model."""
import argparse
import contextlib
import hashlib
import importlib.util
import io
import ipaddress
import json
import os
from pathlib import Path
import random
import resource
import signal
import subprocess
import sys
import tempfile
import time

BENCH = Path(__file__).resolve().parent
PORT = 18796
UPSTREAM_PORT = 18806


class FixturePeers:
    networks = tuple(map(ipaddress.ip_network, ("127.0.0.0/8", "192.168.105.0/24", "192.168.64.0/24")))

    def __contains__(self, address):
        return any(address in network for network in self.networks)


def serve():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tokens", type=Path, required=True)
    parser.add_argument("--steps", required=True)
    parser.add_argument("--log", required=True)
    args = parser.parse_args()
    directory = args.tokens.parent
    spec = importlib.util.spec_from_file_location("production_broker", os.environ["BENCH_BROKER_SOURCE"])
    broker = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(broker)
    broker.UPSTREAMS = {"anthropic": (f"localhost:{UPSTREAM_PORT}", "")}
    broker.Creds.secrets_dir = str(directory)
    os.environ["ANTHROPIC_API_KEY"] = "synthetic-benchmark-key"
    os.environ["SSL_CERT_FILE"] = str(directory / "cert")
    with broker.Server(("0.0.0.0", PORT), args.tokens, FixturePeers()) as server:
        fixture = subprocess.Popen([sys.executable, BENCH / "auth-broker.py",
                                    "--listen", f"127.0.0.1:{UPSTREAM_PORT}", "--tokens", args.tokens,
                                    "--steps", args.steps, "--log", args.log,
                                    "--local-tls", directory / "cert", directory / "key"])
        def stop(signum, frame):
            raise SystemExit(0)

        start = time.process_time()
        signal.signal(signal.SIGTERM, stop)
        try:
            server.serve_forever()
        finally:
            usage = dict(broker_cpu=time.process_time() - start,
                         broker_peak_rss=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)
            fixture.terminate()
            fixture.wait()
            (directory / "usage").write_text(json.dumps(usage))


def compare():
    import common
    import compare_runtimes

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("control", type=Path, help="previous auth-broker.py")
    parser.add_argument("--candidate", type=Path, default=common.ROOT / "broker/auth-broker.py")
    parser.add_argument("--rounds", type=int, default=5, help="measured pairs after one warm-up")
    parser.add_argument("--tokens", type=int, default=8063, help="synthetic historical capabilities")
    args = parser.parse_args()
    rng = random.Random(91234)
    records = "".join(hashlib.sha256(str(i).encode()).hexdigest()[:52] + " anthropic\n"
                      for i in range(args.tokens))
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        common.HOME_ = common.BENCH = directory
        common.PORT = str(PORT)
        (directory / "auth-broker.py").symlink_to(Path(__file__).resolve())
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout",
                        directory / "key", "-out", directory / "cert", "-days", "1",
                        "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        for turn in range(args.rounds + 1):
            agents = ["claude", "opencode"]
            rng.shuffle(agents)
            for agent in agents:
                variants = [("before", args.control), ("after", args.candidate)]
                rng.shuffle(variants)
                for name, source in variants:
                    os.environ["BENCH_BROKER_SOURCE"] = str(source.resolve())
                    (directory / "broker.tokens").write_text(records)
                    flags = ["--env", "BUN_JSC_useConcurrentGC=false",
                             "--env", "BUN_JSC_useConcurrentJIT=false"] if agent == "opencode" else []
                    sys.argv = ["compare_runtimes", "--modes", "kykeon", "--cycles", "4", "-n", "0", *flags, agent]
                    with contextlib.redirect_stdout(io.StringIO()) as output:
                        compare_runtimes.main()
                    row = json.loads(output.getvalue())
                    row.update(json.loads((directory / "usage").read_text()),
                               round=turn, variant=name, historical_tokens=args.tokens)
                    print(json.dumps(row), flush=True)


if __name__ == "__main__":
    if Path(sys.argv[0]).name == "auth-broker.py":
        serve()
    else:
        compare()
