#!/usr/bin/env python3
"""Typecheck the actual production wait/futex bridges against host primitives."""
from pathlib import Path
import sys
import re
source = Path(sys.argv[1]).read_text()
wait = source[source.index("let wait_effects ="):source.index("let apply_abi_writes")]
# Later syscall helpers may be inserted before [syscall]; copy only this
# top-level binding so its host fixture stays independent of their primitives.
futex_start = source.index("let futex_effects ")
following = re.search(r"\n(?=(?:let|module|type|exception|open)\b)", source[futex_start + 1:])
if following is None:
    raise RuntimeError("missing boundary after futex effects")
futex = source[futex_start:futex_start + 1 + following.start()]
assert "Kernel_wait.arg" in futex

arm = re.search(r"^    futex = (.*);$", source, re.MULTILINE)
if arm is None:
    raise RuntimeError("Missing native futex provider")
prefix = """module O=Ocaml_kernel_wait_reference
open O
module Guest=O.Guest
module Lwt=O.Lwt
module Lwt_condition=O.Lwt_condition
module Hashtbl=O.Hashtbl
let changed=O.changed
let mono_ns=O.mono_ns
let real_s=O.real_s
let sleep_ns=O.sleep_ns
let ts_ns=O.ts_ns
let deliverable=O.deliverable
let futex_wake=O.futex_wake
let futexes=O.futexes
"""
Path(sys.argv[2]).write_text(prefix + wait + futex + "\nlet futex th a = " + arm[1] + " a th\n")
