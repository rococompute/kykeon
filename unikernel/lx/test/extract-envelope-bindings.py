#!/usr/bin/env python3
"""Exercise the production checked providers with the original instrumented leaves."""
import markerless_projection
from pathlib import Path
import sys
from syscall_effects_projection import boxed_source

source = markerless_projection.read_source(Path(sys.argv[1]))
guards=boxed_source(source,"logging")
start = guards.index("let syscall_path_log ")
stop = guards.index("(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)", start) if "(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)" in guards else (guards.index("let syscall_routes", start) if "let syscall_routes" in guards else len(guards))
assert "Kernel_runtime_logging.log_path Log.info" in guards[start:stop]
assert "Kernel_runtime_logging.log_unsupported Log.warn" in guards[start:stop]
loggers = markerless_projection.read_source(Path(sys.argv[2]))
Path(sys.argv[3]).write_text('''open Kernel_envelope_native
module Support = Kernel_syscall_support

let path_provider = Support.path_provider (fun ?max:_ address -> Guest.cstring address) trace
let unknown_provider = Support.unknown_provider Hashtbl.mem Hashtbl.replace nsys enosys

let socket_provider = Support.socket_factory
  (fun descriptor ~pair ~internet ~other -> match descriptor.obj.k with
   | Sockpair state -> pair state.creator_pid
   | Sock socket -> internet socket
   | Other -> other ())
  (fun socket -> socket.serr) (fun socket -> socket.stype)
  (fun socket error -> socket.serr <- error)
  (fun view clear_error level option data length ->
    Socket_memory.perform ~clear_error (Socket.get_option view level option data length))
''' + loggers + '''
let path th nr index =
  let proc = th.proc in
  let arg i = reg th i in
  path_provider (syscall_path_log proc th nr) (fun name ->
    filesystem_perform (Filesystem.expand_path filesystem_native proc name
      (fun value -> Filesystem.Fs_done value))) arg index

let syscall th nr category =
  let proc = th.proc in
  let arg i = reg th i in
  match category with
  | Dispatch.Sys_getsockopt -> ret (socket_provider arg (get_fd proc))
  | Dispatch.Sys_unknown -> ret (unknown_provider nr (fun () -> syscall_unsupported_log proc nr))
  | _ -> invalid_arg "envelope category"
''')
