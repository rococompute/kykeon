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

"""
assembly = Path(sys.argv[2]).read_text()
Path(sys.argv[3]).write_text(prefix + assembly + source[start:end])
