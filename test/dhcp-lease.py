#!/usr/bin/env python3
"""Exercise lease renewal, expiry and address reuse on isolated Solo5 Ethernet links."""
import argparse
from contextlib import contextmanager
import ipaddress
from pathlib import Path
import socket
import struct
import subprocess
import tarfile
import tempfile
import time

SERVER = ipaddress.IPv4Address("192.0.2.1").packed
ADDRESS = ipaddress.IPv4Address("192.0.2.5").packed
SERVER_MAC = bytes.fromhex("020000000001")
BROADCAST = b"\xff" * 6


def checksum(data):
    total = sum(struct.unpack("!10H", data))
    while total >> 16:
        total = (total & 65535) + (total >> 16)
    return (~total) & 65535


def dhcp_reply(request, kind, seconds, address=ADDRESS):
    # Direct Ethernet, IPv4 without options, UDP, then BOOTP.
    boot = bytearray(236)
    boot[:4] = bytes([2, 1, 6, 0])
    boot[4:8] = request[46:50]
    boot[16:20] = bytes(4) if kind == 6 else address
    boot[28:34] = request[70:76]
    # Only option 54 identifies the server; siaddr is intentionally zero.
    # Omit T1 and T2 to exercise the lease-relative defaults.
    options = (b"\x63\x82\x53\x63\x35\x01" + bytes([kind]) + b"\x36\x04" + SERVER
               + b"\x01\x04\xff\xff\xff\x00\x03\x04" + SERVER
               + b"\x33\x04" + struct.pack("!I", seconds) + b"\xff")
    payload = boot + options
    udp = struct.pack("!HHHH", 67, 68, 8 + len(payload), 0) + payload
    header = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(udp), 0, 0, 64, 17, 0,
                         SERVER, bytes([255]) * 4)
    header = header[:10] + struct.pack("!H", checksum(header)) + header[12:]
    return BROADCAST + SERVER_MAC + b"\x08\x00" + header + udp


def next_frame(link, matches, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        link.settimeout(max(0.01, deadline - time.monotonic()))
        frame = link.recv(65536)
        if matches(frame):
            return frame
    raise TimeoutError("guest frame not received")


def dhcp_request(link):
    return next_frame(link, lambda f: f[12:14] == b"\x08\x00" and f[23] == 17
                      and f[34:38] == struct.pack("!HH", 68, 67), 12)


def grant(link, seconds):
    link.send(dhcp_reply(dhcp_request(link), 2, seconds))
    link.send(dhcp_reply(dhcp_request(link), 5, seconds))


def check_owner(link, mac):
    query = struct.pack("!HHBBH", 1, 0x0800, 6, 4, 1) + SERVER_MAC + SERVER + bytes(6) + ADDRESS
    link.send(BROADCAST + SERVER_MAC + b"\x08\x06" + query)
    next_frame(link, lambda f: f[12:14] == b"\x08\x06" and f[20:22] == b"\x00\x02"
               and f[22:32] == mac + ADDRESS, 3)


@contextmanager
def guest(args, directory, identity):
    mac = bytes.fromhex(f"0200000000{identity:02x}")
    with tempfile.TemporaryFile() as log:
        link, nic = socket.socketpair(socket.AF_UNIX, socket.SOCK_DGRAM)
        with link, nic:
            command = [args.tender, f"--net:service=@{nic.fileno()}", "--net-mac:service=" + mac.hex(":"),
                       "--mem=4096", "--block:rootfs=" + str(directory / "root.tar"),
                       "--block-sector-size:rootfs=32768", "--", args.image,
                       "--ipv4-only=true", "--cmd=sh", "--console=raw"]
            child = subprocess.Popen(command, pass_fds=(nic.fileno(),), stdin=subprocess.PIPE,
                                     stdout=log, stderr=subprocess.STDOUT)
            nic.close()
            try:
                yield child, link, mac
            except BaseException:
                log.seek(0)
                print(log.read().decode(errors="replace")[-1800:])
                raise
            finally:
                if child.poll() is None:
                    child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
                child.stdin.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tender", type=Path)
    parser.add_argument("image", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        disk = directory / "root.tar"
        with tarfile.open(disk, "w"):
            pass
        with disk.open("ab") as f:
            f.truncate(32768)
        with guest(args, directory, 2) as (first, link, mac):
            grant(link, 8)
            renewal = dhcp_request(link)
            assert renewal[30:34] == SERVER and renewal[54:58] == ADDRESS, "expected unicast renewal"
            check_owner(link, mac)
            link.send(dhcp_reply(renewal, 5, 8))
            # Force expiry after the extension. The first guest should remain alive
            # past its original deadline, then relinquish the IP at the new deadline.
            since_ack = time.monotonic()
            renewal = dhcp_request(link)
            assert renewal[30:34] == SERVER
            time.sleep(1)  # Past the first lease deadline.
            check_owner(link, mac)
            assert first.wait(timeout=7) == 75, "expired lease must stop the guest"
            assert 7 <= time.monotonic() - since_ack <= 11
        with guest(args, directory, 3) as (second, link, mac):
            grant(link, 12)
            renewal = dhcp_request(link)
            check_owner(link, mac)
            link.send(dhcp_reply(renewal, 6, 0))
            assert second.wait(timeout=3) == 75, "NAK must relinquish immediately"
        with guest(args, directory, 4) as (third, link, _):
            grant(link, 4)
            renewal = dhcp_request(link)
            link.send(dhcp_reply(renewal, 5, 8, ipaddress.IPv4Address("192.0.2.6").packed))
            assert third.wait(timeout=3) == 75, "changed address requires a fresh stack"
    print("DHCP renewal, expiry, address reuse, revocation and changed-address checks passed")


if __name__ == "__main__":
    main()
