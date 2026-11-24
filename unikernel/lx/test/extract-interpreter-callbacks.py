#!/usr/bin/env python3
"""Expose byte-exact private callback bodies, preserving each nominal backend."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index('  and expand_marked ')
def body(header,from_index=None):
 begin=source.index(header,start if from_index is None else from_index)
 opening=source.index('(',begin)
 index=opening+1;depth=1;comment=0;quoted=False
 while index<len(source):
  if comment:
   if source.startswith('(*',index):comment+=1;index+=2;continue
   if source.startswith('*)',index):comment-=1;index+=2;continue
  elif quoted:
   if source[index]=='\\':index+=2;continue
   if source[index]=='"':quoted=False
  else:
   if source.startswith('(*',index):comment=1;index+=2;continue
   if source[index]=='"':quoted=True
   elif source[index]=='(':depth+=1
   elif source[index]==')':
    depth-=1
    if depth==0:return source[begin+len(header):index]
  index+=1
 raise SystemExit('callback extraction boundary changed')
output='open Lwt.Infix\ninclude '+sys.argv[3]+'\n'
marked_native=source.find('Shell_fields_native.marked',start)
if marked_native>=0:
 header='(fun payload ->'
 command_start=source.index(header,marked_native)
 command=body(header,command_start)
 arithmetic=body(header,command_start+len(header)+len(command)+1)
else:
 command=body('~command:(fun payload ->')
 arithmetic=body('~arithmetic:(fun payload ->')
output+='let command_callback io out payload =\n'+command+'\n'
output+='let arithmetic_callback expand io out payload =\n'+arithmetic+'\n'
output+='let stage_callback run_cmd io stdin out c input capture =\n'+body('stage=(fun c input capture ->',0)+'\n'
header='consumable=(fun (stdin,out) ->'
if header in source:
 output+='let consumable_callback (stdin,out) =\n'+body(header,0)+'\n'
else:
 begin=source.index('consumable=(',source.index('  and run_cmd '))
 end=source.index('      expand_values=',begin)
 expression=source[begin+len('consumable='):end].rstrip().removesuffix(';')
 output+='let consumable_callback context =\n'+expression+' context\n'
output+='let test_callback expand_marked word =\n'+body('expand_test=(fun word ->',0)+'\n'
Path(sys.argv[2]).write_text(output)
