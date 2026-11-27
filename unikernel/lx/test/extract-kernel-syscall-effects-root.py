#!/usr/bin/env python3
"""Copy the complete actual Source-compiled assembly or byte-exact frozen original."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL SYSCALL EFFECTS ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL SYSCALL EFFECTS ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete syscall effects assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (events_effects,'):raise ValueError('unexpected checked export')
else:
 if not source.startswith('module Events = Kernel_events'):raise ValueError('unexpected frozen assembly')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+'\n# 7429 "kernel.ml"\n'+source+markerless_projection.read_source(Path(sys.argv[3])))
