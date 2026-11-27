#!/usr/bin/env python3
"""Render authenticated output/quoting exports at their original Shell phases."""
from __future__ import annotations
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
def rendered(shell,fragments):
 for part in PARTS:
  begin,end=REGIONS[part]
  if shell.count(begin)!=1 or shell.count(end)!=1:raise ValueError('expected one output binding region: '+part)
  a=shell.index(begin)+len(begin);b=shell.index(end)
  if a>=b:raise ValueError('reversed output binding region: '+part)
  shell=shell[:a]+'\n'+fragments[part]+shell[b:]
 positions=[shell.index(REGIONS[part][0])for part in PARTS]
 if positions!=sorted(positions):raise ValueError('output binding phases reordered')
 return shell
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/shell.ml';before=path.read_text();after=rendered(before,audited_fragments())
 if before!=after:
  if not args.write:raise ValueError('output bindings stale; regenerate and render --write')
  descriptor,temporary=tempfile.mkstemp(prefix='.shell-output-bindings-',dir=path.parent)
  try:
   with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Shell output bindings match audited Soma output.')
if __name__=='__main__':main()
