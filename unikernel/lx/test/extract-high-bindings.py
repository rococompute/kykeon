#!/usr/bin/env python3
"""Exercise checked high-memory entries with the original instrumented model.
Concrete root composition is covered separately by kernel_memory_root_test.
"""
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
from high_entry_projection import entries
current_entries = entries(source, Path(sys.argv[4]).read_text())
prefix = """module O = Ocaml_kernel_high_init_reference
open O
module Process = O.Process
module Memory = O.Memory
module Guest = O.Guest
module Mem = O.Mem
module Hashtbl = O.Hashtbl

"""
assembly = Path(sys.argv[2]).read_text()
Path(sys.argv[3]).write_text(prefix + assembly + current_entries)
