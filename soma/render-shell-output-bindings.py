#!/usr/bin/env python3
"""Render authenticated output/quoting exports at their original Shell phases."""
from __future__ import annotations
import unit_layout
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
ROOT=Path(__file__).resolve().parents[1]
PARTS={'lines': ('lines', 'unlines'),
 'words': ('opt_flags', 'has', 'echo_escapes', 'shell_quote', 'backslash_quote'),
 'format': ('printf_format',)}
REGIONS={part:(f'(* BEGIN SOMA GENERATED SHELL OUTPUT {part.upper()} *)',f'(* END SOMA GENERATED SHELL OUTPUT {part.upper()} *)')for part in PARTS}
PAIRS=dict(REGIONS.values())
def audited_fragments(root=ROOT):
 fragments={}
 for part,exports in PARTS.items():
  name='shell_output_'+part+'_root'
  receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
   raise ValueError('unexpected output binding assumptions/contracts: '+part)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,expected in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=expected:
     raise ValueError('output binding provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  aliases=''.join('let '+export+' = Checked_'+name+'.'+export+'\n'for export in exports)
  if not fragment.startswith('module Checked_'+name+' : sig\n')or not fragment.endswith(aliases):
   raise ValueError('unexpected output binding exports: '+part)
  fragments[part]=fragment
 return fragments
def rendered(shell, fragments):
    return unit_layout.checked_fragments(shell, fragments)
def main():
    unit_layout.main(['shell'])
    return 0
if __name__=='__main__':main()
