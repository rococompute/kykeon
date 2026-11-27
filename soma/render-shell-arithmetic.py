#!/usr/bin/env python3
"""Insert only authenticated compiler output for the complete arithmetic group."""
from __future__ import annotations
import unit_layout
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
ROOT=Path(__file__).resolve().parents[1]
BEGIN='(* BEGIN SOMA GENERATED SHELL ARITHMETIC ASSEMBLY *)'
END='(* END SOMA GENERATED SHELL ARITHMETIC ASSEMBLY *)'
PARTS=(('tokens','arith_tokens',True),('evaluator','arithmetic_evaluator',False),
 ('public','arith',True),('io','arith_io',False),('parameter','parameter_value',True))
def audited_fragment(root=ROOT):
 fragments=[]
 for part,export,generic in PARTS:
  name='shell_arithmetic_'+part+'_root'
  receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
   raise ValueError('unexpected arithmetic assembly audit: '+part)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,expected in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=expected:
     raise ValueError('arithmetic provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  start='module Checked_'+name+' : sig\n'if generic else'let '+export+' =\n'
  end='let '+export+' = Checked_'+name+'.body\n'if generic else'  Checked.body\n'
  if not fragment.startswith(start)or not fragment.endswith(end):
   raise ValueError('unexpected arithmetic export shape: '+part)
  fragments.append(fragment)
 return '\n'.join(fragments)
def rendered(shell, fragment):
    return unit_layout.checked_fragments(shell, fragment)
def main():
    unit_layout.main(['shell'])
    return 0
if __name__=='__main__':main()
