#!/usr/bin/env python3
"""Authenticate and insert the Kernel's three execution/bootstrap phases."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
ROOT=Path(__file__).resolve().parents[1]
EXPORTS={'execution':'(builtin_of_node, (exec_search_effects, (find_exec, (spawn_thread_ref, do_execve_ref))))','dump':'dump','startup':'start_init'}
REGIONS={part:('(* BEGIN SOMA GENERATED KERNEL '+part.upper()+' BOOTSTRAP *)','(* END SOMA GENERATED KERNEL '+part.upper()+' BOOTSTRAP *)')for part in EXPORTS}
PAIRS=dict(REGIONS.values())
def audited_fragments(root=ROOT):
 fragments={}
 for part,export in EXPORTS.items():
  name='kernel_'+part+'_bootstrap_root'
  receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:raise ValueError('unexpected bootstrap audit: '+part)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,expected in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=expected:raise ValueError('bootstrap provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  if not fragment.startswith('let '+export+' =\n')or not fragment.endswith('  Checked.body\n'):raise ValueError('unexpected bootstrap export shape: '+part)
  fragments[part]=fragment
 return fragments
def rendered(kernel,fragments):
 for part in EXPORTS:
  begin,end=REGIONS[part]
  if begin not in kernel and end not in kernel:
   if part=='execution':
    start=kernel.index('let builtin_of_node =')
    stop=kernel.index("(* The dummy shell's [spawn]",start)
    kernel=kernel[:start]+'module Exec = Kernel_exec\nmodule Exec_runtime = Kernel_exec\n'+begin+'\n'+end+'\n\n'+kernel[stop:]
   elif part=='dump':
    start=kernel.index('let dump = Kernel_runtime_logging.dump');stop=kernel.index('\n',start)
    kernel=kernel[:start]+begin+'\n'+end+kernel[stop:]
   else:
    start=kernel.index('let start_init =\n')
    kernel=kernel[:start]+begin+'\n'+end+'\n'
  if kernel.count(begin)!=1 or kernel.count(end)!=1:raise ValueError('expected one complete bootstrap phase: '+part)
  start=kernel.index(begin)+len(begin);stop=kernel.index(end)
  if start>=stop:raise ValueError('reversed bootstrap phase: '+part)
  kernel=kernel[:start]+'\n'+fragments[part]+kernel[stop:]
 # The logger precedes the runtime, and startup publishes only after it exists.
 positions=[kernel.index(REGIONS['execution'][0]),kernel.index('(* BEGIN SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)'),kernel.index(REGIONS['dump'][0]),kernel.index('(* BEGIN SOMA GENERATED KERNEL RUNTIME ASSEMBLY *)'),kernel.index(REGIONS['startup'][0])]
 if positions!=sorted(positions):raise ValueError('execution/bootstrap phases moved across runtime preparation')
 return kernel
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/kernel.ml';before=path.read_text();after=rendered(before,audited_fragments())
 if before!=after:
  if not args.write:raise ValueError('bootstrap assembly stale; regenerate and render --write')
  descriptor,temporary=tempfile.mkstemp(prefix='.kernel-bootstrap-',dir=path.parent)
  try:
   with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Kernel execution/bootstrap phases match audited Soma output.')
if __name__=='__main__':main()
