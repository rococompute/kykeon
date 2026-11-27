#!/usr/bin/env python3
"""Compare the complete current early assembly with its original declarations."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL EARLY ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL EARLY ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete early assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (image_memory,'):raise ValueError('unexpected early exports')
elif not source.startswith('let image_memory ='):raise ValueError('unexpected frozen declarations')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
