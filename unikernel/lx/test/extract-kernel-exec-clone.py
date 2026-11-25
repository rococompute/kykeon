#!/usr/bin/env python3
"""Embed the actual authenticated exec/clone expression or frozen original wiring."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL EXEC CLONE ASSEMBLY *)'
 end='(* END SOMA GENERATED KERNEL EXEC CLONE ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('missing unique checked exec/clone assembly')
 source=source.split(begin,1)[1].split(end,1)[0]
 if not source.strip().startswith('let (exec_effects, (do_execve, (clone_effects, do_clone))) ='):raise ValueError('unexpected checked exec/clone export')
else:
 if not source.startswith('let exec_effects ='):raise ValueError('unexpected frozen exec/clone export')
Path(sys.argv[4]).write_text(Path(sys.argv[2]).read_text()+source+Path(sys.argv[3]).read_text())
