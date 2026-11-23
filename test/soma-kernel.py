"""Runs inside the guest. No model calls, services or real credentials."""
import mmap
import ctypes
import errno
import fcntl
import os
import select
import signal
import socket
import stat
import struct
import subprocess
import sys
import time
import threading

if sys.argv[1:] == ["--driver-check"]:
    print("driver-ready", flush=True)
    assert os.read(0, 1024) == b"driver-policy\n"
    print("soma-driver: ok", flush=True)
    sys.exit(0)

if sys.argv[1:] == ["--program-check"]:
    assert os.read(0, 1024) == b"program-input\n"
    os.write(1, b"soma-program: stdout\n")
    os.write(2, b"soma-program: stderr\n")
    sys.exit(7)


def events(epoll, descriptor, timeout=0):
    return dict(epoll.poll(timeout)).get(descriptor, 0)


# This personality's process identity, group/session and umask bookkeeping.
identity = os.getpid()
assert identity > 0 and os.getppid() >= 0
previous_mask = os.umask(0o077)
assert os.umask(previous_mask) == 0o077
os.setpgid(0, 0)
assert os.getpgid(0) == identity
os.setsid()
assert os.getpgid(0) == identity

# Child cleanup releases pipe writers, publishes status and queues SIGCHLD.
child_notifications = []
previous_sigchld = signal.signal(signal.SIGCHLD, lambda number, frame: child_notifications.append(number))
read_end, write_end = os.pipe()
try:
    child = os.fork()
    if child == 0:
        os.close(read_end)
        os.write(write_end, b"child exit")
        os._exit(23)
    os.close(write_end)
    write_end = None
    assert os.read(read_end, 10) == b"child exit"
    assert os.read(read_end, 1) == b""
    waited, status = os.waitpid(child, 0)
    assert waited == child and os.WIFEXITED(status) and os.WEXITSTATUS(status) == 23
    assert child_notifications == [signal.SIGCHLD]
finally:
    signal.signal(signal.SIGCHLD, previous_sigchld)
    os.close(read_end)
    if write_end is not None:
        os.close(write_end)

# Python's event/join path uses futex wakeups and thread-exit clear_tid.
worker_ready, release_worker = threading.Event(), threading.Event()
worker_results = []
def lifecycle_worker():
    worker_ready.set()
    release_worker.wait()
    worker_results.append("finished")
worker = threading.Thread(target=lifecycle_worker)
worker.start()
assert worker_ready.wait(1)
release_worker.set()
worker.join(1)
assert not worker.is_alive() and worker_results == ["finished"]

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
        assert left.sendmsg([b"ab", b"", b"cde"]) == 5
        buffers = [bytearray(b"??"), bytearray(b"???")]
        count, ancillary, flags, address = right.recvmsg_into(buffers)
        # Preserve this personality's first-iovec-only receive behavior.
        assert count == 2 and buffers == [b"ab", b"???"]
        assert ancillary == [] and flags == 0 and not address
        assert right.recv(3) == b"cde"
        left.close()
        assert events(poller, right.fileno()) & select.EPOLLHUP
        assert right.recv(1) == b""
finally:
    left.close()
    right.close()

# UDP connect sets only the peer; these address roundtrips send no packets.
for family, address in [(socket.AF_INET, "127.0.0.1"),
                        (socket.AF_INET6, "::1"),
                        (socket.AF_INET6, "::ffff:127.0.0.2")]:
    with socket.socket(family, socket.SOCK_DGRAM) as endpoint:
        endpoint.bind((address, 32123))
        assert endpoint.getsockname()[1] == 32123
        endpoint.connect((address, 23456))
        peer = endpoint.getpeername()
        assert peer[1] == 23456
        expected = "127.0.0.1" if address == "::1" else address.removeprefix("::ffff:")
        if family == socket.AF_INET6:
            assert socket.inet_pton(family, peer[0]) == b"\x00"*10 + b"\xff\xff" + socket.inet_aton(expected)
        else:
            assert peer[0] == expected
        assert endpoint.getsockopt(socket.SOL_SOCKET, socket.SO_TYPE) == socket.SOCK_DGRAM
        assert endpoint.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR) == 0
        assert endpoint.getsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF) == 65536

# Gather writes once and return readv progress before an eventual EAGAIN.
read_fd, write_fd = os.pipe()
try:
    os.set_blocking(read_fd, False)
    assert os.writev(write_fd, [b"a", b"", b"bc"]) == 3
    buffers = [bytearray(1), bytearray(2), bytearray(b"????")]
    assert os.readv(read_fd, buffers) == 3
    assert buffers == [b"a", b"bc", b"????"]
finally:
    os.close(read_fd)
    os.close(write_fd)

# Terminal ioctl layouts, metadata and per-fd/status controls roundtrip.
terminal = os.open("/dev/tty", os.O_RDWR)
try:
    saved_attributes = fcntl.ioctl(terminal, 0x5401, bytes(36))
    saved_window = fcntl.ioctl(terminal, 0x5413, bytes(8))
    saved_group = fcntl.ioctl(terminal, 0x540f, bytes(4))
    changed_attributes = bytearray(saved_attributes)
    changed_attributes[12] ^= 8
    try:
        assert fcntl.ioctl(terminal, 0x5402, bytes(changed_attributes)) == bytes(changed_attributes)
        assert fcntl.ioctl(terminal, 0x5401, bytes(36)) == bytes(changed_attributes)
        extended = fcntl.ioctl(terminal, 0x802c542a, bytes(44))
        assert extended[:36] == bytes(changed_attributes)
        assert struct.unpack_from("<II", extended, 36) == (38400, 38400)
        fcntl.ioctl(terminal, 0x402c542b, saved_attributes + bytes(8))
        assert fcntl.ioctl(terminal, 0x5401, bytes(36)) == saved_attributes
        fcntl.ioctl(terminal, 0x5414, struct.pack("<HHHH", 37, 101, 0, 0))
        assert fcntl.ioctl(terminal, 0x5413, bytes(8)) == struct.pack("<HHHH", 37, 101, 0, 0)
        fcntl.ioctl(terminal, 0x5410, struct.pack("<I", identity))
        assert struct.unpack("<I", fcntl.ioctl(terminal, 0x540f, bytes(4)))[0] == identity
        assert struct.unpack("<I", fcntl.ioctl(terminal, 0x5429, bytes(4)))[0] == 1
        fcntl.ioctl(terminal, 0x5450, 0)
        assert fcntl.fcntl(terminal, fcntl.F_GETFD) == 0
        fcntl.ioctl(terminal, 0x5451, 0)
        assert fcntl.fcntl(terminal, fcntl.F_GETFD) & fcntl.FD_CLOEXEC
        fcntl.ioctl(terminal, 0x5421, struct.pack("<I", 1))
        assert fcntl.fcntl(terminal, fcntl.F_GETFL) & os.O_NONBLOCK
        fcntl.ioctl(terminal, 0x5421, struct.pack("<I", 0))
        assert fcntl.fcntl(terminal, fcntl.F_GETFL) & os.O_NONBLOCK == 0
    finally:
        fcntl.ioctl(terminal, 0x5402, saved_attributes)
        fcntl.ioctl(terminal, 0x5414, saved_window)
        fcntl.ioctl(terminal, 0x5410, saved_group)
    # VT query replies use the same screen policy as terminal rendering.
    rows, columns, _, _ = struct.unpack("<HHHH", saved_window)
    queries = b"\x1b7\x1b[2;3H\x1b[6n\x1b[18t\x1b]11;?\x07\x1b8"
    assert os.write(terminal, queries) == len(queries)
    expected = (b"\x1b[2;3R" + ("\x1b[8;%d;%dt" % (rows, columns)).encode()
                + b"\x1b]11;rgb:0000/0000/0000\x1b\\")
    assert os.read(terminal, 256) == expected
finally:
    os.close(terminal)

# Duplicates share open-object position/status but retain per-fd cloexec flags.
libc_descriptor = ctypes.CDLL(None, use_errno=True)
libc_descriptor.syscall.restype = ctypes.c_long
def descriptor_syscall(number, *arguments):
    return libc_descriptor.syscall(ctypes.c_long(number), *(ctypes.c_long(v) for v in arguments))
path = "/tmp/soma-descriptor-file"
with open(path, "wb") as stream:
    stream.write(b"abcdef")
original = os.open(path, os.O_RDWR)
duplicate = os.dup(original)
read_end, replaced = os.pipe()
try:
    assert os.lseek(original, 2, os.SEEK_SET) == 2
    assert os.read(duplicate, 2) == b"cd"
    assert os.lseek(original, 0, os.SEEK_CUR) == 4
    assert struct.unpack("<I", fcntl.ioctl(original, 0x541b, bytes(4)))[0] == 2
    flags = fcntl.fcntl(original, fcntl.F_GETFL)
    assert fcntl.fcntl(duplicate, fcntl.F_SETFL, flags | os.O_APPEND | os.O_NONBLOCK) == 0
    assert fcntl.fcntl(original, fcntl.F_GETFL) & (os.O_APPEND | os.O_NONBLOCK) == os.O_APPEND | os.O_NONBLOCK
    assert fcntl.fcntl(duplicate, fcntl.F_SETFD, 0) == 0
    assert fcntl.fcntl(duplicate, fcntl.F_GETFD) == 0
    assert fcntl.fcntl(original, fcntl.F_GETFD) & fcntl.FD_CLOEXEC
    assert descriptor_syscall(24, original, replaced, os.O_CLOEXEC) == replaced
    assert os.read(read_end, 1) == b""  # replacement closed the only writer
    assert fcntl.fcntl(replaced, fcntl.F_GETFD) & fcntl.FD_CLOEXEC
    assert os.read(replaced, 2) == b"ef"
    assert descriptor_syscall(24, original, original, 0) == -1
    assert ctypes.get_errno() == errno.EINVAL
    first = fcntl.fcntl(original, fcntl.F_DUPFD, 100)
    second = fcntl.fcntl(original, fcntl.F_DUPFD_CLOEXEC, first + 1)
    assert descriptor_syscall(436, first, second, 4) == 0
    assert fcntl.fcntl(first, fcntl.F_GETFD) & fcntl.FD_CLOEXEC
    assert fcntl.fcntl(second, fcntl.F_GETFD) & fcntl.FD_CLOEXEC
    assert descriptor_syscall(436, first, second, 0) == 0
    assert descriptor_syscall(25, first, fcntl.F_GETFD, 0) == -1
    assert ctypes.get_errno() == errno.EBADF
finally:
    for descriptor in [original, duplicate, read_end, replaced]:
        os.close(descriptor)
    os.unlink(path)

read_end, write_end = os.pipe()
extra_writer = os.dup(write_end)
os.close(write_end)
try:
    assert os.write(extra_writer, b"retained") == 8
    assert struct.unpack("<I", fcntl.ioctl(read_end, 0x541b, bytes(4)))[0] == 8
    assert os.read(read_end, 8) == b"retained"
    os.close(extra_writer)
    extra_writer = None
    assert os.read(read_end, 1) == b""
finally:
    os.close(read_end)
    if extra_writer is not None:
        os.close(extra_writer)

# A too-small dirent buffer must leave the entry available for the next call.
directory = "/tmp/soma-vector-directory"
os.mkdir(directory)
with open(directory + "/alpha", "wb") as stream:
    stream.write(b"entry")
descriptor = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
try:
    libc_vector = ctypes.CDLL(None, use_errno=True)
    libc_vector.syscall.restype = ctypes.c_long
    raw_entry = ctypes.create_string_buffer(64)
    def getdents(capacity):
        return libc_vector.syscall(61, descriptor, ctypes.cast(raw_entry, ctypes.c_void_p), capacity)
    assert getdents(23) == -1 and ctypes.get_errno() == errno.EINVAL
    for expected_position, expected_name in [(1, b"."), (2, b"..")]:
        assert getdents(24) == 24
        assert struct.unpack_from("<Q", raw_entry.raw, 8)[0] == expected_position
        assert raw_entry.raw[18] == 4
        assert raw_entry.raw[19:].split(b"\x00", 1)[0] == expected_name
    assert getdents(24) == -1 and ctypes.get_errno() == errno.EINVAL
    assert getdents(64) == 32
    assert struct.unpack_from("<Q", raw_entry.raw, 8)[0] == 3
    assert struct.unpack_from("<H", raw_entry.raw, 16)[0] == 32
    assert raw_entry.raw[18] == 8
    assert raw_entry.raw[19:].split(b"\x00", 1)[0] == b"alpha"
    assert getdents(64) == 0
    with open(directory + "/beta", "wb") as stream:
        stream.write(b"new entry")
    assert os.lseek(descriptor, 0, os.SEEK_SET) == 0
    refreshed = []
    while True:
        count = getdents(64)
        if count == 0:
            break
        offset = 0
        while offset < count:
            length = struct.unpack_from("<H", raw_entry.raw, offset + 16)[0]
            refreshed.append(raw_entry.raw[offset + 19:offset + length].split(b"\x00", 1)[0])
            offset += length
    assert refreshed == [b".", b"..", b"alpha", b"beta"]
finally:
    os.close(descriptor)
os.unlink(directory + "/alpha")
os.unlink(directory + "/beta")
os.rmdir(directory)

# Error-only send paths make no network requests or packets.
with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as endpoint:
    try:
        endpoint.send(b"unconnected")
        raise AssertionError("unconnected stream send succeeded")
    except OSError as error:
        assert error.errno == errno.EPIPE
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as endpoint:
    try:
        endpoint.send(b"no destination")
        raise AssertionError("destination-free datagram send succeeded")
    except OSError as error:
        assert error.errno in (errno.EDESTADDRREQ, errno.ENETUNREACH)

# Eventfd semaphore reads decrement one at a time, then become nonblocking.
descriptor = os.eventfd(2, os.EFD_SEMAPHORE | os.EFD_NONBLOCK)
try:
    assert os.eventfd_read(descriptor) == 1
    assert os.eventfd_read(descriptor) == 1
    try:
        os.eventfd_read(descriptor)
        raise AssertionError("empty eventfd unexpectedly readable")
    except BlockingIOError as error:
        assert error.errno == errno.EAGAIN
finally:
    os.close(descriptor)

# A blocking timer read waits, fires once, then a nonblocking read is empty.
libc_timer = ctypes.CDLL(None, use_errno=True)
descriptor = libc_timer.syscall(85, 1, 0)
assert descriptor >= 0
try:
    spec = ctypes.create_string_buffer(struct.pack("<qqqq", 0, 0, 0, 1000000))
    assert libc_timer.syscall(86, descriptor, 0, ctypes.cast(spec, ctypes.c_void_p), 0) == 0
    assert struct.unpack("<Q", os.read(descriptor, 8))[0] == 1
    os.set_blocking(descriptor, False)
    try:
        os.read(descriptor, 8)
        raise AssertionError("disarmed timer unexpectedly readable")
    except BlockingIOError as error:
        assert error.errno == errno.EAGAIN
finally:
    os.close(descriptor)

for _ in range(8):
    with mmap.mmap(-1, 8192) as mapping:
        mapping[4094:4100] = b"mapped"
        assert mapping[4094:4100] == b"mapped"

# Preserve data through growing/moving and shrinking anonymous mappings.
with mmap.mmap(-1, 8192) as mapping:
    mapping[:8] = b"remapped"
    mapping.resize(16384)
    assert mapping[:8] == b"remapped" and mapping[8192:8200] == b"\x00" * 8
    mapping.resize(4096)
    assert mapping[:8] == b"remapped"
    mapping.madvise(mmap.MADV_DONTNEED)
    assert mapping[:8] == b"\x00" * 8

# Shared file mappings reuse storage; file writes mirror into shared views.
path = "/tmp/soma-shared-mapping"
with open(path, "w+b") as stream:
    stream.write(b"original" + b"\x00" * (4096-8))
    stream.flush()
    with mmap.mmap(stream.fileno(), 4096, flags=mmap.MAP_SHARED) as left:
        with mmap.mmap(stream.fileno(), 4096, flags=mmap.MAP_SHARED) as right:
            with mmap.mmap(stream.fileno(), 4096, flags=mmap.MAP_PRIVATE) as private:
                left[:4] = b"view"
                assert right[:4] == b"view" and private[:8] == b"original"
                os.pwrite(stream.fileno(), b"file", 0)
                assert left[:4] == right[:4] == b"file"
                assert private[:8] == b"original"
os.unlink(path)

# Demand-paged high reservations use little physical memory despite the span.
libc_mapping = ctypes.CDLL(None, use_errno=True)
libc_mapping.syscall.restype = ctypes.c_long
def mapping_syscall(number, *arguments):
    return libc_mapping.syscall(ctypes.c_long(number), *(ctypes.c_long(value) for value in arguments))
assert mapping_syscall(222, 0, 0, 3, 0x22, -1, 0) == -1
assert ctypes.get_errno() == errno.EINVAL
region = mapping_syscall(222, 0, 1 << 30, 3, 0x22, -1, 0)
assert region >= 0x100000000
try:
    first = ctypes.c_ubyte.from_address(region)
    second = ctypes.c_ubyte.from_address(region + 4096)
    first.value, second.value = 17, 29
    assert (first.value, second.value) == (17, 29)
    child = os.fork()
    if child == 0:
        if (first.value, second.value) != (17, 29):
            os._exit(41)
        first.value = 99
        os._exit(0 if first.value == 99 else 42)
    waited, status = os.waitpid(child, 0)
    assert waited == child and status == 0
    assert (first.value, second.value) == (17, 29)
    assert mapping_syscall(222, region, 4096, 3, 0x32, -1, 0) == region
    assert first.value == 0 and second.value == 29
    second.value = 31
    assert mapping_syscall(233, region + 4096, 4096, 4) == 0
    assert second.value == 0
finally:
    assert mapping_syscall(215, region, 1 << 30) == 0

# Re-exec an image while the parent still owns it, then load another inode
# at the same link address to exercise shared and fully private placement.
probe = "import os; print('image child', flush=True)"
for _ in range(3):
    assert subprocess.check_output([sys.executable, "-c", probe]) == b"image child\n"
copy_path = "/tmp/soma-private-python"
with open(sys.executable, "rb") as source:
    with os.fdopen(os.open(copy_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o755), "wb") as target:
        while True:
            chunk = source.read(512 * 1024)
            if not chunk:
                break
            target.write(chunk)
try:
    child_env = dict(os.environ, PYTHONHOME=sys.prefix)
    assert subprocess.check_output([copy_path, "-c", probe], env=child_env) == b"image child\n"
finally:
    os.unlink(copy_path)

# Executable replacement through direct/nested hashbangs and PATH search.
exec_inner = "/tmp/soma-exec-inner"
exec_outer = "/tmp/soma-exec-outer"
exec_invalid = "/tmp/soma-exec-invalid"
def write_executable(path, text):
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o755), "w") as stream:
        stream.write(text)
try:
    write_executable(exec_inner, "#!" + sys.executable + " -I\nimport sys; print(repr(sys.argv[1:]), flush=True)\n")
    assert subprocess.check_output([exec_inner, "direct", "two words"]) == b"['direct', 'two words']\n"
    write_executable(exec_outer, "#!" + exec_inner + " middle\nignored script body\n")
    assert subprocess.check_output([exec_outer, "tail"]) == b"['middle', '/tmp/soma-exec-outer', 'tail']\n"
    path_env = dict(os.environ, PATH="/tmp")
    path_probe = "import os; os.execve('soma-exec-inner', ['soma-exec-inner', 'path'], dict(os.environ))"
    assert subprocess.check_output([sys.executable, "-c", path_probe], env=path_env) == b"['path']\n"
    for text, expected_errno in [("#!   \n", errno.ENOEXEC), ("#!/no/such/interpreter\n", errno.ENOENT), ("invalid executable\n", errno.ENOEXEC)]:
        write_executable(exec_invalid, text)
        try:
            subprocess.check_output([exec_invalid])
        except OSError as error:
            assert error.errno == expected_errno, (text, error)
        else:
            raise AssertionError(("invalid executable accepted", text))
finally:
    for path in (exec_inner, exec_outer, exec_invalid):
        os.unlink(path)

# Descriptor-relative proc paths retain their first component and final slash.
fs_directory = "/tmp/soma-filesystem-paths"
os.mkdir(fs_directory)
os.mkdir(fs_directory + "/child")
with open(fs_directory + "/first-tail", "wb") as stream:
    stream.write(b"proc fd path")
directory_fd = os.open(fs_directory, os.O_RDONLY | os.O_DIRECTORY)
try:
    with open("/proc/self/fd/%d/first-tail" % directory_fd, "rb") as stream:
        assert stream.read() == b"proc fd path"
    child_fd = os.open("/proc/thread-self/fd/%d/child/" % directory_fd,
                       os.O_RDONLY | os.O_DIRECTORY)
    os.close(child_fd)
finally:
    os.close(directory_fd)
with open("/proc/self/cmdline", "rb") as stream:
    command_line = stream.read()
assert command_line.endswith(b"\x00") and sys.argv[0].encode() in command_line.split(b"\x00")
with open("/proc/%d/cmdline" % os.getpid(), "rb") as stream:
    assert stream.read() == command_line
os.unlink(fs_directory + "/first-tail")
os.rmdir(fs_directory + "/child")
os.rmdir(fs_directory)

# Filesystem syscall actions preserve directory-relative paths and fd state.
fs_directory = "/tmp/soma-filesystem-actions"
os.mkdir(fs_directory)
directory_fd = os.open(fs_directory, os.O_RDONLY | os.O_DIRECTORY)
original_directory = os.getcwd()
try:
    os.mkdir("child", dir_fd=directory_fd)
    descriptor = os.open("file", os.O_CREAT | os.O_RDWR, 0o640, dir_fd=directory_fd)
    try:
        assert os.write(descriptor, b"abcdef") == 6
        os.ftruncate(descriptor, 3)
        assert os.fstat(descriptor).st_size == 3
    finally:
        os.close(descriptor)
    os.symlink("file", "symlink", dir_fd=directory_fd)
    assert os.readlink("symlink", dir_fd=directory_fd) == "file"
    assert stat.S_ISLNK(os.stat("symlink", dir_fd=directory_fd, follow_symlinks=False).st_mode)
    assert os.stat("symlink", dir_fd=directory_fd).st_size == 3
    os.link("file", "hardlink", src_dir_fd=directory_fd, dst_dir_fd=directory_fd)
    assert os.stat("file", dir_fd=directory_fd).st_ino == os.stat("hardlink", dir_fd=directory_fd).st_ino
    os.rename("file", "renamed", src_dir_fd=directory_fd, dst_dir_fd=directory_fd)
    with open(fs_directory + "/renamed", "rb") as stream:
        assert stream.read() == b"abc"
    os.fchdir(directory_fd)
    assert os.getcwd() == fs_directory
    os.chdir("child")
    assert os.getcwd() == fs_directory + "/child"
    os.chdir(original_directory)
    for name in ("renamed", "hardlink", "symlink"):
        os.unlink(name, dir_fd=directory_fd)
    os.rmdir("child", dir_fd=directory_fd)
finally:
    os.chdir(original_directory)
    os.close(directory_fd)
os.rmdir(fs_directory)
descriptor = os.memfd_create("soma-filesystem", os.MFD_CLOEXEC)
try:
    assert fcntl.fcntl(descriptor, fcntl.F_GETFD) & fcntl.FD_CLOEXEC
    assert os.write(descriptor, b"memory file") == 11
    os.lseek(descriptor, 0, os.SEEK_SET)
    assert os.read(descriptor, 11) == b"memory file"
finally:
    os.close(descriptor)

path = "/tmp/soma-kernel-stat"
with open(path, "wb") as stream:
    stream.write(b"x" * 513)
metadata = os.stat(path)
assert stat.S_ISREG(metadata.st_mode)
assert metadata.st_size == 513 and metadata.st_blocks == 2
assert metadata.st_uid == metadata.st_gid == 1000
assert metadata.st_nlink == 1 and metadata.st_blksize == 4096
assert metadata.st_dev == 0x801 and metadata.st_rdev == 0
assert metadata.st_atime == metadata.st_mtime == metadata.st_ctime
buffer = ctypes.create_string_buffer(256)
libc = ctypes.CDLL(None, use_errno=True)
libc.syscall.restype = ctypes.c_long
result = libc.syscall(ctypes.c_long(291), ctypes.c_int(-100), ctypes.c_char_p(path.encode()),
                      ctypes.c_int(0), ctypes.c_uint(0x7ff), ctypes.cast(buffer, ctypes.c_void_p))
assert result == 0, (result, ctypes.get_errno())
raw = buffer.raw
assert struct.unpack_from("<II", raw, 0) == (0x7ff, 4096)
assert struct.unpack_from("<IIIH", raw, 16) == (1, 1000, 1000, metadata.st_mode)
assert struct.unpack_from("<QQQ", raw, 32) == (metadata.st_ino, 513, 2)
for offset in [64, 80, 96, 112]:
    assert struct.unpack_from("<Q", raw, offset)[0] == int(metadata.st_mtime)
    assert struct.unpack_from("<I", raw, offset + 8)[0] == 0
assert struct.unpack_from("<IIII", raw, 128) == (0, 0, 8, 1)
os.unlink(path)
assert os.uname() == ("Linux", "mirage", "6.8.0-mirage", "#1 SMP PREEMPT kykeon", "aarch64")
time.sleep(0.001)

print("soma-kernel: ok (pipes, epoll edges, eventfd semaphore, timer waits, socketpairs, IPv4/IPv6 addresses, socket options, vectored I/O, directory records, mappings, stat/statx, uname)", flush=True)
