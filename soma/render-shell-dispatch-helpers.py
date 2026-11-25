#!/usr/bin/env python3
"""Render authenticated Source exports for Shell parsing, lookup and launch."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
ROOT=Path(__file__).resolve().parents[1]
BEGIN='(* BEGIN SOMA GENERATED SHELL DISPATCH HELPERS *)'
END='(* END SOMA GENERATED SHELL DISPATCH HELPERS *)'
PARTS=(('parse','parse_tokens',True),('lookup','lookup_effects',False),('external','external_',False))
def audited_fragment(root=ROOT):
 fragments=[]
 for part,export,generic in PARTS:
  name='shell_dispatch_'+part+'_root'
  receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
   raise ValueError('unexpected dispatch helper assumptions/contracts: '+part)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,expected in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=expected:
     raise ValueError('dispatch helper provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  start='module Checked_'+name+' : sig\n'if generic else'let '+export+' =\n'
  end='let '+export+' = Checked_'+name+'.body\n'if generic else'  Checked.body\n'
  if not fragment.startswith(start)or not fragment.endswith(end):raise ValueError('unexpected dispatch export shape: '+part)
  fragments.append(fragment)
 return '\n'.join(fragments)
def rendered(shell,fragment):
 if BEGIN not in shell and END not in shell:
  start=shell.index('let parse_tokens toks =')
  end=shell.index('(* BEGIN SOMA GENERATED SHELL COMMAND DISPATCH *)',start)
  shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
 if shell.count(BEGIN)!=1 or shell.count(END)!=1:raise ValueError('expected one complete dispatch helpers region')
 start=shell.index(BEGIN)+len(BEGIN);end=shell.index(END)
 if start>=end:raise ValueError('reversed dispatch helpers region')
 return shell[:start]+'\n'+fragment+shell[end:]
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/shell.ml';before=path.read_text();after=rendered(before,audited_fragment())
 if before!=after:
  if not args.write:raise ValueError('dispatch helpers stale; regenerate and render --write')
  descriptor,temporary=tempfile.mkstemp(prefix='.shell-dispatch-helpers-',dir=path.parent)
  try:
   with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Shell dispatch helpers match audited Soma output.')
if __name__=='__main__':main()
