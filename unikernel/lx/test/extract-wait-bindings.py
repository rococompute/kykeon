#!/usr/bin/env python3
"""Typecheck the actual production wait/futex bridges against host primitives."""
import markerless_projection
from pathlib import Path
import sys
import re
from syscall_effects_projection import boxed_source
from descriptor_readiness_projection import boxed_wait
source = markerless_projection.read_source(Path(sys.argv[1]))
wait = boxed_wait(source)
# Later syscall helpers may be inserted before [syscall]; copy only this
# top-level binding so its host fixture stays independent of their primitives.
futex_source=boxed_source(source,"futex")
futex_start = futex_source.index("let futex_effects ")
following = re.search(r"\n(?=(?:let|module|type|exception|open)\b)", futex_source[futex_start + 1:])
if following is None:
    raise RuntimeError("missing boundary after futex effects")
futex = futex_source[futex_start:futex_start + 1 + following.start()]
assert "Kernel_guest_services.futex" in futex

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
let wait_alive (thread : O.thread) = thread.alive
let set_wait_interrupt (thread : O.thread) interrupt = thread.interrupt <- interrupt
let futex_wake=O.futex_wake
let futexes=O.futexes
"""
Path(sys.argv[2]).write_text(prefix + wait + futex + """
let futex th a =
  Kernel_syscall_providers.apply_arguments Kernel_wait.futex futex_effects a th
""")
