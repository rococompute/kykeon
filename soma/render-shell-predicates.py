#!/usr/bin/env python3
"""Render only authenticated compiler output for the public predicate bindings."""
from __future__ import annotations
import unit_layout
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
ROOT=Path(__file__).resolve().parents[1]
PARTS={'with': 'test_eval_with', 'public': 'test_eval', 'expr': 'expr_eval'}
REGIONS={part:(f'(* BEGIN SOMA GENERATED SHELL PREDICATE {part.upper()} *)',
               f'(* END SOMA GENERATED SHELL PREDICATE {part.upper()} *)')for part in PARTS}
PAIRS=dict(REGIONS.values())
def audited_fragments(root=ROOT):
 fragments={}
 for part,export in PARTS.items():
  name='shell_predicate_'+part+'_root'
  receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
   raise ValueError('unexpected predicate root assumptions/contracts: '+part)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,expected in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=expected:
     raise ValueError('predicate provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  if not fragment.startswith('let '+export+' =\n')or not fragment.endswith('  Checked.body\n'):
   raise ValueError('unexpected predicate export shape: '+part)
  fragments[part]=fragment
 return fragments
def rendered(shell, fragments):
    return unit_layout.checked_fragments(shell, fragments)
def main():
    unit_layout.main(['shell'])
    return 0
if __name__=='__main__':main()
