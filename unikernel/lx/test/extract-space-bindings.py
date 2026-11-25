#!/usr/bin/env python3
"""Exercise checked high-memory entries against the frozen space model.
The concrete root has separate native/bytecode coverage.
"""
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
from high_entry_projection import entries
current_entries = entries(source, Path(sys.argv[4]).read_text())
header = """(* Generated from the current kernel.ml; test-only runtime boundaries. *)
module Memory = Kernel_memory
module Process = Kernel_process
module R = Ocaml_kernel_space_reference
module Guest = R.Guest
module Mem = R.Mem
module Hashtbl = R.Hashtbl
 type hvm = { mutable high_state : int Memory.space_state }
 type proc = { mutable process_state : (int,int,int,Guest.space,hvm,int) Process.process_state }
let hvm_page p address = p.process_state.Process.proc_space + address
"""
assembly = Path(sys.argv[2]).read_text()
Path(sys.argv[3]).write_text(header + assembly + current_entries)
