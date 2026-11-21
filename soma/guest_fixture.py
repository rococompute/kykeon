#!/usr/bin/env python3
"""Deterministic Linux/AArch64 ELF: write(1, message), exit(*x3).
No assembler, downloaded payload, network, or model calls needed.
"""
import struct
import sys

message = b"hello from Soma guest"
displacement = 9 * 4 - 4
adr = 0x10000001 | ((displacement & 3) << 29) | ((displacement >> 2) << 5)
code = struct.pack("<9I", 0xD2800020, adr, 0xD2800002 | (len(message) << 5),
                   0xD2800808, 0xD4000001, 0xF9400060, 0xD2800BA8,
                   0xD4000001, 0x14000000) + message
ident = b"\x7fELF\x02\x01\x01" + bytes(9)
header = struct.pack("<16sHHIQQQIHHHHHH", ident, 2, 183, 1, 0x200000,
                     64, 0, 0, 64, 56, 1, 0, 0, 0)
segment = struct.pack("<IIQQQQQQ", 1, 5, 0x100, 0x200000, 0x200000,
                      len(code), 4096, 4096)
image = header + segment
image += bytes(0x100 - len(image)) + code
image += bytes(4096 - len(image))
with open(sys.argv[1], "wb") as output:
    output.write(image)
