#!/usr/bin/env python3
"""Expose byte-exact private callback bodies, preserving each nominal backend."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
checked_parsed='(* BEGIN SOMA GENERATED SHELL PARSED INTERPRETER *)' in source
start=0 if checked_parsed else (source.index('  and expand_marked ') if '  and expand_marked ' in source else source.index('  let rec expand_marked '))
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
if checked_parsed:
 from parsed_callbacks_projection import callbacks
 output+=callbacks(source)
elif marked_native>=0:
 header='(fun payload ->'
 command_start=source.index(header,marked_native)
 command=body(header,command_start)
 arithmetic=body(header,command_start+len(header)+len(command)+1)
else:
 command=body('~command:(fun payload ->')
 arithmetic=body('~arithmetic:(fun payload ->')
if not checked_parsed:
 output+='let command_callback io out payload =\n'+command+'\n'
 output+='let arithmetic_callback expand io out payload =\n'+arithmetic+'\n'
if 'Shell_script.run_list' in source:
 output+='let stage_callback run_cmd io stdin out command input capture =\n'
 output+='  Shell_script.stage io (subshell io) (fun c stdin out -> run_cmd c ~stdin out) Buffer.add_string stdin out command input capture\n'
else:
 output+='let stage_callback run_cmd io stdin out c input capture =\n'+body('stage=(fun c input capture ->',0)+'\n'
header='consumable=(fun (stdin,out) ->'
if 'Shell_script.run_command' in source:
 output+='let consumable_callback context = Shell_script.consumable_context consumable context\n'
elif header in source:
 output+='let consumable_callback (stdin,out) =\n'+body(header,0)+'\n'
else:
 begin=source.index('consumable=(',source.index('  and run_cmd '))
 end=source.index('      expand_values=',begin)
 expression=source[begin+len('consumable='):end].rstrip().removesuffix(';')
 output+='let consumable_callback context =\n'+expression+' context\n'
if 'Shell_script_simple.run' in source:
 output+='let test_callback expand_marked word =\n'
 output+='  Shell_script_simple.test_word (fun split word -> expand_marked ~split word) to_pattern display word\n'
else:
 output+='let test_callback expand_marked word =\n'+body('expand_test=(fun word ->',0)+'\n'
Path(sys.argv[2]).write_text(output)
