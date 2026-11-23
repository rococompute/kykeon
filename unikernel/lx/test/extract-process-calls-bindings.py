#!/usr/bin/env python3
"""Compile the current production bridge and selected arms against fake resources."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
header='''(* Extracted from current kernel.ml, test-only primitive resources. *)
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
start=source.index('module Process_calls =')
end=source.index('(* ---------------- the system call table',start)
bridge=source[start:end]
start=source.index('  | Dispatch.Sys_execve ->')
end=source.index('  | Dispatch.Sys_signal',start)
arms=source[start:end]
startup=source[source.index('let start_init ~argv'):]
Path(sys.argv[2]).write_text(header+bridge+'\nlet syscall th path_arg a call=let p=th.proc in match call with\n'+arms+' |_->assert false\n'+startup)
