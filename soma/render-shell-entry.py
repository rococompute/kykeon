#!/usr/bin/env python3
"""Render authenticated script body, mutual binding and public run declarations."""
from __future__ import annotations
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
def rendered(shell,fragment):
 if BEGIN not in shell and END not in shell:
  anchor='let script_body command run_script io (src : string) stdin out : int Lwt.t =\n'
  if shell.count(anchor)!=1:raise ValueError('expected one original script entry group')
  shell=shell[:shell.index(anchor)]+BEGIN+'\n'+END+'\n'
 if shell.count(BEGIN)!=1 or shell.count(END)!=1:raise ValueError('expected one script entry region')
 first=shell.index(BEGIN)+len(BEGIN);last=shell.index(END)
 if first>=last or shell[last+len(END):].strip():raise ValueError('script entry must remain the final ordered group')
 return (shell[:first]+'\n'+fragment+shell[last:]).rstrip('\n')+'\n'
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/shell.ml';before=path.read_text();after=rendered(before,audited_fragment())
 if before!=after:
  if not args.write:raise ValueError('script entry assembly stale; regenerate and render --write')
  descriptor,temporary=tempfile.mkstemp(prefix='.shell-entry-',dir=path.parent)
  try:
   with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Shell entry assembly matches authenticated Soma output.')
if __name__=='__main__':main()
