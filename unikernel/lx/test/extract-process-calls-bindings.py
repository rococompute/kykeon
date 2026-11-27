#!/usr/bin/env python3
"""Replay the frozen live process bridge and current checked arms against fake resources."""
import markerless_projection
from pathlib import Path
import sys
from syscall_projection import route_fields
source, signature, providers = (markerless_projection.read_source(Path(path)) for path in sys.argv[1:4])
header='''(* Frozen live callbacks with test-only primitive resources and current checked dispatch. *)
module R=Ocaml_kernel_process_calls_reference
open R
module Process=R.Process
module Guest=R.Guest
module Dispatch=Kernel_syscall
type proc=R.proc
type thread=R.thread
let procs=R.procs
let init_exit= !(R.init_exit)
let console_tty=R.console_tty
let init_pid=R.init_pid
let trace=R.trace
let new_proc=R.new_proc
let new_thread=R.new_thread
let thread_exit=R.thread_exit
let proc_exit=R.proc_exit
let do_execve=R.do_execve
let wait_until=R.wait_until
let spawn_thread=R.spawn_thread
let spawn_thread_ref=ref R.spawn_thread
let install_fd p obj=R.install p obj;0
type obj_kind=Null|Tty of int
let mkobj=function Null->R.object_new None|Tty tty->R.object_new(Some tty)
module Log=struct
 let info body=R.log "log.info" (fun()->body(fun fmt->Printf.ksprintf(fun _->())fmt))
 let err body=R.log "log.err" (fun()->body(fun fmt->Printf.ksprintf(fun _->())fmt))
end
'''
assert "Kernel_process_live.build_effects" in source and "Kernel_process_live.start_init" in source
frozen=markerless_projection.read_source(Path(sys.argv[4]))
end=frozen.index("let start_init ~argv")
bridge="module Process_calls = Kernel_process_calls\n"+frozen[:end]
fields = route_fields(signature, providers, "process_call", {
    "process_run": "Kernel_syscall_providers.apply_process "
                   "(fun arg path -> process_call_effects ~arg ~path) Process_calls.native_run",
    "process": "(fun thread -> thread.proc)",
    "read_register": "(fun _ index -> a index)",
    "path_argument": "(fun _ _ _ _ index -> path_arg index)",
})
startup=frozen[end:]
entry = '''
let syscall th path_arg a kind =
  let routes = Kernel_syscall_dispatch.{
''' + fields + '''
  } in
  Kernel_syscall_dispatch.dispatch_with routes (fun _ _ _ -> kind) 0 0 th 0
'''
Path(sys.argv[5]).write_text(header + bridge + entry + startup)
