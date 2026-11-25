#!/usr/bin/env python3
"""Compile the actual readiness bridges using matching host object fields."""
from pathlib import Path
import sys
from descriptor_readiness_projection import component
source=Path(sys.argv[1]).read_text()
body=component(source,[('readiness','readiness_effects'),('poll_obj','poll_obj'),('ready_mask','ready_mask'),('gen_of','gen_of'),('epi_events','epi_events')])
prefix='''open Kernel_objects.Layout
let mono_ns=Ocaml_kernel_ready_reference.mono_ns
'''
Path(sys.argv[2]).write_text(prefix+body)
