#!/usr/bin/env python3
"""Embed the actual authenticated program expression or frozen original wiring."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)'
 end='(* END SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('missing unique checked program assembly')
 source=source.split(begin,1)[1].split(end,1)[0]
 if not source.strip().startswith('let (program_effects, (spawn_program, (run_program, run_builtin))) ='):raise ValueError('unexpected checked program export')
else:
 if not source.startswith('let program_effects ='):raise ValueError('unexpected frozen program export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
