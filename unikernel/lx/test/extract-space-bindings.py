#!/usr/bin/env python3
"""Compile the exact production initialization glue against fake primitives."""
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
start = source.index("let ensure_hvm p =")
end = source.index("(* Decide where process", start)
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
Path(sys.argv[3]).write_text(header + assembly + source[start:end])
