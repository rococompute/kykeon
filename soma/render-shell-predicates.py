#!/usr/bin/env python3
"""Render only authenticated compiler output for the public predicate bindings."""
from __future__ import annotations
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
def rendered(shell,fragments):
 for part in PARTS:
  begin,end=REGIONS[part]
  if shell.count(begin)!=1 or shell.count(end)!=1:raise ValueError('expected one predicate region: '+part)
  first=shell.index(begin)+len(begin);last=shell.index(end)
  if first>=last:raise ValueError('reversed predicate region: '+part)
  shell=shell[:first]+'\n'+fragments[part]+shell[last:]
 positions=[shell.index(REGIONS[part][0])for part in PARTS]
 if positions!=sorted(positions):raise ValueError('predicate setup order changed')
 return shell
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/shell.ml';before=path.read_text();after=rendered(before,audited_fragments())
 if before!=after:
  if not args.write:raise ValueError('predicate bindings stale; regenerate and render --write')
  descriptor,temporary=tempfile.mkstemp(prefix='.shell-predicates-',dir=path.parent)
  try:
   with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Shell predicate bindings match audited Soma output.')
if __name__=='__main__':main()
