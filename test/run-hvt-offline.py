#!/usr/bin/env python3
"""Check the offline launcher's quiet, transmitting and signalled exit paths."""
import errno
from pathlib import Path
import select
import signal
import socket
import subprocess
import sys
import time
import unittest

launcher = Path(__file__).resolve().parents[1] / "scripts/run-hvt-offline.py"


def tender(network, mode):
    fd = int(network.split("@")[1])
    with socket.socket(fileno=fd) as guest:
        if mode == "traffic":
            for _ in range(256):
                while True:
                    try:
                        guest.send(b"x" * 1500)
                        break
                    except OSError as error:
                        if error.errno != errno.ENOBUFS:
                            raise
                        time.sleep(0.001)
        elif mode == "signal":
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            print("ready", flush=True)
            signal.pause()
    return 37


class OfflineLauncherTest(unittest.TestCase):
    def run_guest(self, mode, signum=None):
        with subprocess.Popen(
            [sys.executable, launcher, "service", Path(__file__).resolve(), mode],
            stdout=subprocess.PIPE,
        ) as wrapper:
            try:
                if signum is not None:
                    self.assertTrue(select.select([wrapper.stdout], [], [], 5)[0])
                    self.assertEqual(wrapper.stdout.readline(), b"ready\n")
                    wrapper.send_signal(signum)
                return wrapper.wait(timeout=5)
            finally:
                if wrapper.poll() is None:
                    wrapper.kill()

    def test_exit(self):
        for mode in ("quiet", "traffic"):
            with self.subTest(mode=mode):
                self.assertEqual(self.run_guest(mode), 37)

    def test_forwarded_signals(self):
        for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
            with self.subTest(sig=sig):
                self.assertEqual(self.run_guest("signal", sig), 128 + sig)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1].startswith("--net:"):
        sys.exit(tender(*sys.argv[1:]))
    unittest.main()
