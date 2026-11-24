#!/usr/bin/env python3
"""Compile the actual readiness bridges using matching host object fields."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
body=source[source.index('let readiness_effects ='):source.index('let deliverable th')]
prefix='''open Kernel_objects.Layout
let mono_ns=Ocaml_kernel_ready_reference.mono_ns
'''
Path(sys.argv[2]).write_text(prefix+body)
