#!/usr/bin/env python3
"""Exercise checked high-memory entries with the original instrumented model.
Concrete root composition is covered separately by kernel_memory_root_test.
"""
import markerless_projection
from pathlib import Path
import sys

source = markerless_projection.read_source(Path(sys.argv[1]))
from high_entry_projection import entries
current_entries = entries(source, markerless_projection.read_source(Path(sys.argv[4])))
prefix = """module O = Ocaml_kernel_high_init_reference
open O
module Process = O.Process
module Memory = O.Memory
module Guest = O.Guest
module Mem = O.Mem
module Hashtbl = O.Hashtbl

"""
assembly = markerless_projection.read_source(Path(sys.argv[2]))
Path(sys.argv[3]).write_text(prefix + assembly + current_entries)
