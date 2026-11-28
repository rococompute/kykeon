#!/usr/bin/env python3
"""Attach an isolated Ethernet endpoint to a Solo5 network device."""

import argparse
import signal
import socket
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("network")
    parser.add_argument("tender")
    parser.add_argument("arguments", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    guest, sink = socket.socketpair(socket.AF_UNIX, socket.SOCK_DGRAM)
    with guest, sink:
        command = (args.tender, f"--net:{args.network}=@{guest.fileno()}", *args.arguments)
        child = subprocess.Popen(command, pass_fds=(guest.fileno(),))
        guest.close()

        def forward_signal(signum, _frame):
            child.send_signal(signum)

        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(signum, forward_signal)
        sink.settimeout(0.1)
        while child.poll() is None:
            try:
                sink.recv(65536)
            except TimeoutError:
                pass
        return child.returncode if child.returncode >= 0 else 128 - child.returncode


if __name__ == "__main__":
    raise SystemExit(main())
