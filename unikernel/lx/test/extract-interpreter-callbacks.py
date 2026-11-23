#!/usr/bin/env python3
"""Expose byte-exact private callback bodies, preserving each nominal backend."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index('  and expand_marked ')
def body(header):
 begin=source.index(header,start)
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
output+='let command_callback io out payload =\n'+body('~command:(fun payload ->')+'\n'
output+='let arithmetic_callback expand io out payload =\n'+body('~arithmetic:(fun payload ->')+'\n'
Path(sys.argv[2]).write_text(output)
