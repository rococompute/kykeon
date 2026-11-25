#!/usr/bin/env python3
"""Embed only the authenticated checked source and packed logger initializer."""
import argparse,hashlib,json,os,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
BEGIN='(* BEGIN SOMA GENERATED KERNEL LOGGER *)'
END='(* END SOMA GENERATED KERNEL LOGGER *)'
def audited_fragment(root=ROOT):
 fragments=[]
 for name in ['kernel_log_source_root','kernel_logger_root']:
  receipt=json.loads((root/'build'/('soma-'+name+'.json')).read_text())
  if receipt['properties']or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:raise ValueError('unexpected logger contracts/assumptions')
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for filename,digest in receipt[section].items():
    if Path(filename).name!=filename or hashlib.sha256((base/filename).read_bytes()).hexdigest()!=digest:raise ValueError('logger provenance differs: '+filename)
  fragment=(root/'unikernel/lx'/(name+'.rendered')).read_text()
  tail='let src = Checked_kernel_log_source_root.body\n'if name=='kernel_log_source_root'else'module Log = (val Checked_kernel_logger_root.body)\n'
  if not fragment.startswith('module Checked_'+name+' : sig\n')or not fragment.endswith(tail):raise ValueError('unexpected checked logger phase export')
  fragments.append(fragment)
 return '\n'.join(fragments)

def rendered(kernel,fragment):
 if BEGIN not in kernel and END not in kernel:
  first='let src = Logs.Src.create "lx" ~doc:"Linux personality"\n';last='module Log = (val Logs.src_log src : Logs.LOG)\n'
  if kernel.count(first)!=1 or kernel.count(last)!=1:raise ValueError('expected one original logger initializer')
  a=kernel.index(first);b=kernel.index(last,a)+len(last);kernel=kernel[:a]+BEGIN+'\n'+END+'\n'+kernel[b:]
 if kernel.count(BEGIN)!=1 or kernel.count(END)!=1:raise ValueError('expected one logger region')
 a=kernel.index(BEGIN)+len(BEGIN);b=kernel.index(END)
 if a>=b:raise ValueError('reversed logger region')
 return kernel[:a]+'\n'+fragment+kernel[b:]
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');args=parser.parse_args()
 path=ROOT/'unikernel/lx/kernel.ml';before=path.read_text();after=rendered(before,audited_fragment())
 if before!=after:
  if not args.write:raise ValueError('logger initializer stale; regenerate and render --write')
  fd,temporary=tempfile.mkstemp(prefix='.kernel-logger-',dir=path.parent)
  try:
   with os.fdopen(fd,'w')as stream:stream.write(after)
   os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
  finally:
   if os.path.exists(temporary):os.unlink(temporary)
 print('Kernel source and logger match authenticated Soma output.')
if __name__=='__main__':main()
