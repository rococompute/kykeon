#!/usr/bin/env python3
"""Insert only authenticated compiler output for the complete arithmetic group."""
from __future__ import annotations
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
def rendered(shell,fragment):
 if BEGIN not in shell and END not in shell:
  start=shell.index('let arith_tokens expr =')
  end=shell.index('(* ---------- words ----------',start)
  shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
 if shell.count(BEGIN)!=1 or shell.count(END)!=1:raise ValueError('expected one complete arithmetic region')
 start=shell.index(BEGIN)+len(BEGIN);end=shell.index(END)
 if start>=end:raise ValueError('reversed arithmetic region')
 return shell[:start]+'\n'+fragment+shell[end:]
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/shell.ml';before=path.read_text();after=rendered(before,audited_fragment())
 if before!=after:
  if not args.write:raise ValueError('arithmetic assembly is stale; regenerate and render --write')
  descriptor,temporary=tempfile.mkstemp(prefix='.shell-arithmetic-',dir=path.parent)
  try:
   with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Shell arithmetic assembly matches audited Soma output.')
if __name__=='__main__':main()
