#!/usr/bin/env python3
"""Retain polymorphic nominal-layout witnesses around current checked policies."""
import markerless_projection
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
 source=markerless_projection.read_source(Path(sys.argv[1]))
 if '(* BEGIN SOMA GENERATED KERNEL IO ASSEMBLY *)' in source:
    # The concrete Root now owns real native layouts. The old nominal-layout
    # tests deliberately instantiate other object/thread types. Keep their
    # exact original assembly witness and existing field instrumentation;
    # kernel_io_root_test separately exercises the actual generated Root.
    begin='(* BEGIN SOMA GENERATED KERNEL IO ASSEMBLY *)'
    end='(* END SOMA GENERATED KERNEL IO ASSEMBLY *)'
    if source.count(begin)!=1 or source.count(end)!=1:
       raise ValueError('expected one actual checked object-I/O root')
    fragment=source.split(begin,1)[1].split(end,1)[0]
    if 'Kernel_io_effect_provider.make' not in fragment or 'Object_io_runtime.make_effects' not in fragment:
       raise ValueError('checked Root no longer uses the observed policies')
    source=('module Object_io=Kernel_object_io\nmodule Object_io_runtime=Kernel_object_io\n'+
       markerless_projection.read_source(Path('ocaml_kernel_io_root_original.txt'))+'\n(* ---------------- filesystem primitives *)\n')
 a=source.index('module Object_io=');b=source.index('let queue_transport_write',a)
 first=source[a:b]
 raw = first.index("let io_effects ")
 if "Kernel_io_effect_provider.make" not in first[raw:]:
    raise RuntimeError("expected the checked concrete object effects")
 # The frozen instrumented branch uses its own nominal layouts. The same
 # executable also exercises the production provider on actual layouts.
 first = first[:raw] + markerless_projection.read_source(Path(sys.argv[2]))
 start=first.index('let object_io_native =')
 end=first.index('let io_source',start)
 # The frozen test owns a distinct object algebra with observed field leaves.
 # Bind it to the same checked I/O record with the production field selectors.
 owned='\n'.join(f"""    (function {kind} value -> Some (Observed.{field} value) | _ -> None)"""
                  for kind,field in [('Event','event_count'),('Event','event_generation'),
                    ('Timer','timer_ticks'),('Timer','timer_next'),('Timer','timer_interval')])
 observed="""let object_io_native =
  let module P=Kernel_object_io in
  let view o =
    let kind=Observed.kind o in
    match kind with
    | Reg _ -> P.view_file () | Dirh _ -> P.view_directory ()
    | Null -> P.view_null () | Zero -> P.view_zero () | Rand -> P.view_random ()
    | Tty tty -> P.view_terminal tty | PipeR pipe -> P.view_reader pipe
    | PipeW pipe -> P.view_writer pipe | Sockpair {rx;tx} -> P.view_pair rx tx
    | Event _ -> P.view_event kind | Timer _ -> P.view_timer kind
    | Sock socket -> P.view_socket socket | Epoll _ -> P.view_other () in
  let kind_word = P.get_kind_word
""" + owned + """
    (fun () -> assert false) in
  P.make_intrinsics view Observed.flags Tty.readable Observed.pipe_buffer
    (P.get_pipe_word Observed.pipe_readers Observed.pipe_writers Observed.pipe_generation)
    kind_word
    (P.unwrap_owned (function Event value -> Some (Observed.event_semaphore value) | _ -> None)
      (fun () -> assert false))
    (P.get_socket_word Observed.socket_type Observed.socket_error)
    (P.get_socket_flag Observed.socket_connecting Observed.socket_eof)
    Observed.socket_flow Observed.socket_buffer
    (fun socket -> Queue.is_empty (Observed.socket_queue socket))
    Observed.socket_peer Observed.network Buffer.length String.length
    P.native_ready_source (P.native_read_plan String.length) (P.native_write_plan String.length)
    Transport.send_plan
"""
 first=first[:start]+observed+first[end:]
 a=source.index('let object_io_effects =');b=source.index('(* ---------------- filesystem primitives',a)
 second=source[a:b]
 # The raw witnesses instantiate the same production factory once each,
 # using either a unit thread or the borrowed mutable liveness marker.
 code = '''module For_thread (Thread : sig type t end) = struct
let io_effects (thread : Thread.t) = io_effects thread
'''
 second=code+second+'end\ninclude For_thread (struct type t = unit end)\n'
 header='''(* Frozen polymorphic assembly with current checked policies and observed fake layouts. *)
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
 Path(sys.argv[3]).write_text(header+instrument(first)+instrument(second))
