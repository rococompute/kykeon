"""Inspect bytes allocated to regular files, including APFS private extents."""
import ctypes
import os
import struct
from pathlib import Path


class Attributes(ctypes.Structure):
    _fields_ = [("bitmap_count", ctypes.c_uint16), ("reserved", ctypes.c_uint16),
                ("common", ctypes.c_uint32), ("volume", ctypes.c_uint32),
                ("directory", ctypes.c_uint32), ("file", ctypes.c_uint32),
                ("extended", ctypes.c_uint32)]


getattrlist = ctypes.CDLL(None, use_errno=True).getattrlist
getattrlist.argtypes = [ctypes.c_char_p, ctypes.POINTER(Attributes), ctypes.c_void_p,
                        ctypes.c_size_t, ctypes.c_ulong]
PRIVATE_SIZE = Attributes(5, 0, 0, 0, 0, 0, 8)


def file_usage(path):
    info = path.stat()
    buf = ctypes.create_string_buffer(12)
    if getattrlist(os.fsencode(path), ctypes.byref(PRIVATE_SIZE), buf, len(buf), 0x20):
        raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()), path)
    length, private = struct.unpack("=Iq", buf.raw)
    if length != len(buf):
        raise ValueError(f"missing private size for {path}")
    return {"logical": info.st_size, "allocated": info.st_blocks * 512, "private": private}


if __name__ == "__main__":
    import json
    import sys
    for name in sys.argv[1:]:
        print(json.dumps({"file": name, **file_usage(Path(name))}))
