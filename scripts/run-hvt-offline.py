#!/usr/bin/env python3
"""Attach an isolated Ethernet endpoint to a Solo5 network device."""

import argparse
import selectors
import signal
import socket
import subprocess


def drain_until_exit(child, sink):
    # Wake the selector on SIGCHLD even when the guest sends no packets.
    reader, writer = socket.socketpair()
    with reader, writer, selectors.DefaultSelector() as events:
        writer.setblocking(False)
        events.register(reader, selectors.EVENT_READ)
        events.register(sink, selectors.EVENT_READ)
        previous_handler = signal.signal(signal.SIGCHLD, lambda *_: None)
        previous_fd = signal.set_wakeup_fd(writer.fileno(), warn_on_full_buffer=False)
        try:
            while child.poll() is None:
                for key, _ in events.select():
                    if key.fileobj is reader:
                        reader.recv(65536)
                    else:
                        try:
                            sink.recv(65536)
                        except ConnectionResetError:
                            # On macOS the tender can close its network fd before exiting.
                            events.unregister(sink)
        finally:
            signal.set_wakeup_fd(previous_fd)
            signal.signal(signal.SIGCHLD, previous_handler)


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
        drain_until_exit(child, sink)
        return child.returncode if child.returncode >= 0 else 128 - child.returncode


if __name__ == "__main__":
    raise SystemExit(main())
