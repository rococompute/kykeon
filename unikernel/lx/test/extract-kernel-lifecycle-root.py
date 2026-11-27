#!/usr/bin/env python3
"""Copy the actual complete generated lifecycle/creation assembly or frozen original."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL LIFECYCLE ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL LIFECYCLE ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one checked complete lifecycle group')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (futexes, (lifecycle_effects,'):raise ValueError('unexpected lifecycle export')
else:
 if not source.startswith('let futexes ='):raise ValueError('unexpected frozen lifecycle export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
