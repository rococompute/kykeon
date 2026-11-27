#!/usr/bin/env python3
"""Render authenticated script body, mutual binding and public run declarations."""
from __future__ import annotations
import unit_layout
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
ROOT=Path(__file__).resolve().parents[1]
BEGIN='(* BEGIN SOMA GENERATED SHELL ENTRY ASSEMBLY *)'
END='(* END SOMA GENERATED SHELL ENTRY ASSEMBLY *)'
PARTS=(('body','script_body'),('binding','(command, run_script)'),('public','run'))
def audited_fragment(root=ROOT):
 fragments=[]
 for part,export in PARTS:
  name='shell_entry_'+part+'_root';receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
   raise ValueError('unexpected script entry audit: '+part)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,digest in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=digest:
     raise ValueError('script entry provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  if not fragment.startswith('let '+export+' =\n')or not fragment.endswith('  Checked.body\n'):
   raise ValueError('unexpected script entry export: '+part)
  fragments.append(fragment)
 return '\n'.join(fragments)
def rendered(shell, fragment):
    return unit_layout.checked_fragments(shell, fragment)
def main():
    unit_layout.main(['shell'])
    return 0
if __name__=='__main__':main()
