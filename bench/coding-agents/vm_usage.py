"""macOS VM process accounting from libproc. Bytes and CPU seconds."""
import ctypes
import subprocess

lib = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
libc = ctypes.CDLL("/usr/lib/libSystem.dylib")


class TB(ctypes.Structure):
    _fields_ = [("n", ctypes.c_uint32), ("d", ctypes.c_uint32)]


tb = TB()
libc.mach_timebase_info(ctypes.byref(tb))
# rusage_info_v4 as 64-bit words after the 16-byte uuid (index 0-1):
# 2 user 3 system 4,5 wakeups 6 pageins 7 wired 8 resident 9 phys_footprint, 18/19 disk I/O bytes, 30 lifetime_max_phys_footprint


def usage(pid):
    buf = (ctypes.c_uint64 * 64)()
    if lib.proc_pid_rusage(pid, 4, ctypes.byref(buf)):
        return None
    k = tb.n / tb.d / 1e9
    return dict(cpu=(buf[2] + buf[3]) * k, rss=buf[8], foot=buf[9], peak_foot=buf[30],
                pageins=buf[6], disk_read_bytes=buf[18], disk_write_bytes=buf[19])


def pids(name):
    o = subprocess.run(["pgrep", "-f", name], capture_output=True, text=True).stdout.split()
    return {int(x) for x in o}


