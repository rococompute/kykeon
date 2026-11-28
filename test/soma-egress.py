"""Exercise the actual boot policy through connect(2), in an isolated VM."""
import errno
import socket

for address, port, permitted in [
    ("10.0.0.0", 443, True),
    ("10.255.255.255", 443, True),
    ("127.0.0.1", 22, True),
    ("11.0.0.0", 443, False),
    ("10.1.2.3", 80, False),
    ("127.0.0.2", 22, False),
    ("127.0.0.1", 23, False),
    ("192.168.105.1", 443, False),
]:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as endpoint:
        endpoint.setblocking(False)
        status = endpoint.connect_ex((address, port))
        if permitted:
            assert status in (0, errno.EINPROGRESS), (address, port, status)
        else:
            assert status == errno.EACCES, (address, port, status)
print("soma-egress: ok (actual boot rules, CIDR boundaries and configured ports)", flush=True)
