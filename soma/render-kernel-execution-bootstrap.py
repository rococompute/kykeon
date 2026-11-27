#!/usr/bin/env python3
"""Authenticate and insert the Kernel's three execution/bootstrap phases."""
from __future__ import annotations
import unit_layout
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
def rendered(kernel, fragments):
    return unit_layout.checked_fragments(kernel, fragments)
def main():
    unit_layout.main(['kernel'])
    return 0
if __name__=='__main__':main()
