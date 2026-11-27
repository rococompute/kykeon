#!/usr/bin/env python3
"""Copy actual generated production assembly or the byte-exact frozen group."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one checked image/mapping group')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (fixed_images, (in_resv,'):raise ValueError('unexpected checked image/mapping export')
else:
 if not source.startswith('let fixed_images ='):raise ValueError('unexpected frozen image/mapping export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+'\n# 1821 "kernel.ml"\n'+source+markerless_projection.read_source(Path(sys.argv[3])))
