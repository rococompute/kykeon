#!/usr/bin/env python3
"""Typecheck the actual production wait/futex bridges against host primitives."""
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
wait = source[source.index("let wait_effects ="):source.index("let apply_abi_writes")]
futex = source[source.index("let futex_effects "):source.index("let syscall th nr")]
arm = next(line.split("->", 1)[1].strip() for line in source.splitlines()
           if line.startswith("  | Dispatch.Sys_futex ->"))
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
Path(sys.argv[2]).write_text(prefix + wait + futex + "let futex th a = " + arm + "\n")
