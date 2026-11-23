#!/usr/bin/env python3
"""Compile actual production high-memory bridges against matching host types."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
body=source[source.index('let high_init_effects ='):source.index('(* Decide where process [p]')]
prefix="""module O=Ocaml_kernel_high_init_reference
open O
module Process=O.Process
module Memory=O.Memory
module Guest=O.Guest
module Mem=O.Mem
module Hashtbl=O.Hashtbl
let hvm_page=O.hvm_page
"""
Path(sys.argv[2]).write_text(prefix+body)
