#!/usr/bin/env python3
"""Copy the actual checked complete scanner assembly or its frozen original."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL SCANNER ASSEMBLY *)';end='(* END SOMA GENERATED SHELL SCANNER ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one checked scanner assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (scanner_api_native,'):raise ValueError('unexpected checked scanner export')
else:
 if not source.startswith('let scanner_api_native ='):raise ValueError('unexpected frozen scanner export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
