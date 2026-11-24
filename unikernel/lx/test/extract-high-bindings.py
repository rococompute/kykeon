#!/usr/bin/env python3
"""Run the actual high-memory entries with instrumented native providers."""
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
start = source.index("let ensure_hvm p =")
end = source.index("(* Decide where process [p]", start)
prefix = """module O = Ocaml_kernel_high_init_reference
open O
module Process = O.Process
module Memory = O.Memory
module Guest = O.Guest
module Mem = O.Mem
module Hashtbl = O.Hashtbl

let high_init_effects =
  Kernel_high_init.build_live_operations
    (fun owner -> owner.process_state)
    (fun owner state -> owner.process_state <- state)
    (fun state -> state.Process.proc_pid)
    (fun state -> state.Process.proc_space)
    (fun state -> state.Process.proc_hvm)
    (fun state -> state.Process.proc_gspace)
    Process.with_space Process.with_owned_space Process.with_hvm Process.with_gspace
    Memory.space_initial Memory.space_fork (fun high -> high.high_state)
    (fun high_state -> { high_state })
    (fun lo hi delta page cow_lo cow_hi -> { Guest.lo; hi; delta; page; cow_lo; cow_hi })
    (fun window -> ((window.Guest.lo,window.Guest.hi),window.Guest.delta))
    Guest.high_base Mem.lo (fun () -> !Mem.hi)
    Guest.space_new Guest.space_new_ro Hashtbl.create O.hvm_page Guest.Fault

"""
Path(sys.argv[2]).write_text(prefix + source[start:end])
