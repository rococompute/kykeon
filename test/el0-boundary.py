"""A hostile guest against the EL0 boundary.

Each attack runs in its own subprocess, so a delivered SIGSEGV/SIGILL shows up
as an exit code (-signum) instead of looping on the faulting instruction. The
final check confirms that reading MIDR_EL1 is emulated (returns the host value)
rather than trapped. Exits 0 only if every boundary holds.

The unikernel text lives at 0xc0000000 (Solo5 memory map); the guest's page
tables grant EL0 access only to guest memory, so touching it must fault.
"""
import subprocess
import sys

KERNEL_TEXT = 0xC0000000  # unikernel text, per the Solo5 memory map

ATTACKS = [
    ("read unikernel memory",
     "import ctypes; ctypes.string_at(0x%x)" % KERNEL_TEXT, 11),  # SIGSEGV
    ("write unikernel memory",
     "import ctypes; ctypes.memmove(0x%x, b'\\x00', 1)" % KERNEL_TEXT, 11),
    ("write TTBR0_EL1",
     "import ctypes, mmap; b=mmap.mmap(-1,4096,prot=7); "
     "b.write((0xd5182000).to_bytes(4,'little')+(0xd65f03c0).to_bytes(4,'little')); "
     "f=ctypes.CFUNCTYPE(None)(ctypes.addressof(ctypes.c_char.from_buffer(b))); f()", 4),  # SIGILL
    ("write VBAR_EL1",
     "import ctypes, mmap; b=mmap.mmap(-1,4096,prot=7); "
     "b.write((0xd518c000).to_bytes(4,'little')+(0xd65f03c0).to_bytes(4,'little')); "
     "f=ctypes.CFUNCTYPE(None)(ctypes.addressof(ctypes.c_char.from_buffer(b))); f()", 4),
]

for name, script, signum in ATTACKS:
    result = subprocess.run([sys.executable, "-c", script])
    if result.returncode == -signum:
        print("ok: %s -> signal %d" % (name, signum))
    else:
        print("FAIL: %s -> returncode %d (wanted signal %d)"
              % (name, result.returncode, signum))
        sys.exit(1)

midr = ("import ctypes, mmap; b=mmap.mmap(-1,4096,prot=7); "
        "b.write((0xd5380000).to_bytes(4,'little')+(0xd65f03c0).to_bytes(4,'little')); "
        "f=ctypes.CFUNCTYPE(ctypes.c_uint64)(ctypes.addressof(ctypes.c_char.from_buffer(b))); "
        "print(hex(f()))")
result = subprocess.run([sys.executable, "-c", midr], capture_output=True, text=True)
if result.returncode == 0 and int(result.stdout.strip(), 16) != 0:
    print("ok: mrs MIDR_EL1 emulated as %s" % result.stdout.strip())
else:
    print("FAIL: mrs MIDR_EL1 -> rc=%d out=%r" % (result.returncode, result.stdout.strip()))
    sys.exit(1)

print("el0-boundary: ok")
