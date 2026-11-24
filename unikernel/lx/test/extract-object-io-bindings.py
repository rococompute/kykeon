#!/usr/bin/env python3
"""Compile the actual object-I/O bridge with individual field reads observed."""
from pathlib import Path
import re,sys

def instrument(text):
    fields={'o':{'k':'kind','fl':'flags','pos':'position'},'p':{'pbuf':'pipe_buffer','readers':'pipe_readers','writers':'pipe_writers','pgen':'pipe_generation'},
      'e':{'cnt':'event_count','sema':'event_semaphore','egen':'event_generation'},'t':{'ticks':'timer_ticks','next':'timer_next','interval':'timer_interval'},
      'k':{'stype':'socket_type','rx':'socket_buffer','serr':'socket_error','eof':'socket_eof','flow':'socket_flow','connecting':'socket_connecting','udpq':'socket_queue','peer':'socket_peer'}}
    # Production leaf names differ from the frozen original binding names.
    fields['socket']=fields['k'];fields['event']=fields['e']
    for var in ['rx','tx']:fields[var]=fields['p']
    for var,items in fields.items():
      for field,getter in items.items():
       text=re.sub(r'\b'+var+r'\.'+field+r'\b(?!\s*<-)',r'(Observed.'+getter+' '+var+')',text)
    text=text.replace('(if write then tx else rx).pbuf','(Observed.pipe_buffer (if write then tx else rx))')
    text=text.replace('!Net.stack','(Observed.network ())')
    # Generic execution boundaries are observable separately from planning.
    text=text.replace('  { Io_runtime.read_file','  let ()=emit "io.effects" [] in\n  { Io_runtime.read_file')
    text=text.replace('fun field value -> match field, (Observed.kind o) with','fun field value -> emit "io.set" [string_of_int value]; match field, (Observed.kind o) with')
    return text

if __name__=='__main__':
 source=Path(sys.argv[1]).read_text()
 a=source.index('module Object_io=');b=source.index('let rec transport_effects',a)
 first=source[a:b]
 a=source.index('let object_io_effects =');b=source.index('(* ---------------- filesystem primitives',a)
 second=source[a:b]
 # The fake wait does not constrain its thread type. Hoist the actual
 # memory-only partial application so the replay still accepts borrowed
 # thread witnesses of any type under OCaml's value restriction.
 runner=re.search(r'^  perform=(Io_runtime\.perform .*);$',second,flags=re.M)
 if runner is None:
    raise ValueError("missing production I/O runner")
 second='let perform_io = '+runner.group(1)+'\n'+second[:runner.start()]+'  perform=perform_io;'+second[runner.end():]
 header='''(* Current production binding, primitive fakes only. *)
open Lwt.Infix
open Ocaml_kernel_object_io_reference
module Io=Kernel_io
module Io_runtime=struct
 include Kernel_io
 let perform memory effects program=emit "io.perform" [];perform memory effects program
end
module Transport=Kernel_transport
module Transport_runtime=struct
 let perform effects plan=emit "transport.perform" [];Transport.perform effects plan
end
let transport_effects socket network =
 let provider = Ocaml_kernel_object_io_reference.transport_effects socket network in
 {Transport.allowed=provider.allowed;random_byte=provider.random_byte;port=provider.port;
  set=provider.set;listen=provider.listen;send=provider.send;queue_write=provider.queue_write;
  enqueue=provider.enqueue;notify=provider.notify}
'''
 Path(sys.argv[2]).write_text(header+instrument(first)+instrument(second))
