#!/usr/bin/env python3
"""Copy actual compiler output or the complete frozen original into one fixture."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL IO ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL IO ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one actual checked I/O assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (object_io_native, (io_source, (io_effects, (queue_transport_write, (transport_effects, (object_io_effects, (obj_read, (obj_write, sock_send)))))))) ='):raise ValueError('unexpected checked I/O export')
else:
 if not source.startswith('let object_io_native ='):raise ValueError('unexpected frozen I/O export')
# Both expressions remain in their original unit's diagnostic namespace.
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+'\n# 128 "kernel.ml"\n'+source+markerless_projection.read_source(Path(sys.argv[3])))
