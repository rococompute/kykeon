#!/usr/bin/env python3
"""Typecheck the complete compiled assembly against the frozen original."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL DESCRIPTOR READINESS ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL DESCRIPTOR READINESS ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete descriptor/readiness assembly')
 body=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not body.startswith('let (reg,'):raise ValueError('unexpected checked export')
 # The public wrapper stays genuinely polymorphic in its result.
 wrapper=source.split(end,1)[1].split('module Object_io=',1)[0]
 expected='let wait_until ?deadline th condition =\n  Kernel_wait_root.wait_until wait_effects ?deadline th condition\n'
 if wrapper.strip()!=expected.strip():raise ValueError('generic public wait wrapper changed')
 source=body+wrapper
else:
 if not source.startswith('let reg, set_reg ='):raise ValueError('unexpected frozen assembly')
Path(sys.argv[4]).write_text(Path(sys.argv[2]).read_text()+'\n# 75 "kernel.ml"\n'+source+Path(sys.argv[3]).read_text())
