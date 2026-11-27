#!/usr/bin/env python3
"""Embed the actual authenticated runtime expression or frozen original wiring."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL RUNTIME ASSEMBLY *)'
 end='(* END SOMA GENERATED KERNEL RUNTIME ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('missing unique checked runtime assembly')
 source=source.split(begin,1)[1].split(end,1)[0]
 if not source.strip().startswith('let (runtime_config, (runtime_effects, (run, spawn_thread))) ='):raise ValueError('unexpected checked runtime export')
else:
 if not source.startswith('let runtime_config ='):raise ValueError('unexpected frozen runtime export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
