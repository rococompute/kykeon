"""Runs inside the guest. No model calls, services or real credentials."""
import mmap
import os
import select
import socket


def events(epoll, descriptor, timeout=0):
    return dict(epoll.poll(timeout)).get(descriptor, 0)


read_fd, write_fd = os.pipe()
try:
    with select.epoll() as poller:
        poller.register(read_fd, select.EPOLLIN | select.EPOLLET)
        assert poller.poll(0) == []
        assert os.write(write_fd, b"a") == 1
        assert events(poller, read_fd) & select.EPOLLIN
        assert poller.poll(0) == []
        # A new write is a new edge even while buffered data remains readable.
        assert os.write(write_fd, b"b") == 1
        assert events(poller, read_fd) & select.EPOLLIN
        assert os.read(read_fd, 2) == b"ab"
        assert poller.poll(0) == []
        assert poller.poll(0.002) == []
        os.close(write_fd)
        write_fd = None
        assert events(poller, read_fd) & select.EPOLLHUP
        assert os.read(read_fd, 1) == b""
finally:
    os.close(read_fd)
    if write_fd is not None:
        os.close(write_fd)

read_fd, write_fd = os.pipe()
try:
    os.set_blocking(write_fd, False)
    poller = select.poll()
    poller.register(write_fd, select.POLLOUT)
    assert dict(poller.poll(0))[write_fd] & select.POLLOUT
    assert os.write(write_fd, b"x" * 65536) == 65536
    assert poller.poll(0) == []
    assert os.read(read_fd, 1) == b"x"
    assert dict(poller.poll(0))[write_fd] & select.POLLOUT
finally:
    os.close(read_fd)
    os.close(write_fd)

descriptor = os.eventfd(0, os.EFD_CLOEXEC | os.EFD_NONBLOCK)
try:
    with select.epoll() as poller:
        poller.register(descriptor, select.EPOLLIN | select.EPOLLET)
        assert poller.poll(0) == []
        os.eventfd_write(descriptor, 1)
        assert events(poller, descriptor) & select.EPOLLIN
        assert poller.poll(0) == []
        os.eventfd_write(descriptor, 1)
        assert events(poller, descriptor) & select.EPOLLIN
        assert os.eventfd_read(descriptor) == 2
        assert poller.poll(0) == []
finally:
    os.close(descriptor)

left, right = socket.socketpair()
try:
    with select.epoll() as poller:
        poller.register(right.fileno(), select.EPOLLIN | select.EPOLLET)
        assert poller.poll(0) == []
        assert left.send(b"pair") == 4
        assert events(poller, right.fileno()) & select.EPOLLIN
        assert right.recv(4) == b"pair"
        assert poller.poll(0) == []
        left.close()
        assert events(poller, right.fileno()) & select.EPOLLHUP
        assert right.recv(1) == b""
finally:
    left.close()
    right.close()

for _ in range(8):
    with mmap.mmap(-1, 8192) as mapping:
        mapping[4094:4100] = b"mapped"
        assert mapping[4094:4100] == b"mapped"

print("soma-kernel: ok (pipes, epoll edges, eventfd, timed waits, socketpairs, mappings)", flush=True)
