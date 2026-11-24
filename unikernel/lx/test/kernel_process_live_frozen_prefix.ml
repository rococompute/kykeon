open Kernel_objects.Layout
open Kernel_proc_layout.Layout
module Process = Kernel_process
module Process_calls = Kernel_process_calls

let procs = Hashtbl.create 8
let console_tty = ref None
let init_pid = ref 0
let trace = ref false
let init_exit, _ = Lwt.wait ()
let events = ref []
let note what words = events := (what,words) :: !events

let new_proc ?parent () =
  let process_state = Process.initial 61 (Option.map (fun p -> p.process_state) parent) (Hashtbl.create 6) (Hashtbl.create 6) in
  let p = {process_state} in
  Hashtbl.replace procs process_state.Process.proc_pid p;
  note "new_process" [process_state.Process.proc_pid];
  p

let mkobj ?(fl=2) ?(path="/") k =
  let typ = match k with Null -> 0 | Tty _ -> 1 | _ -> -1 in
  note "new_object" [typ];
  {k;fl;pos=0;refs=1;opath=path}

let install_fd ?(cloexec=false) ?(min=0) p obj =
  let table = p.process_state.Process.proc_fds in
  let rec next n = if Hashtbl.mem table n then next (n+1) else n in
  let n = next min in
  Hashtbl.replace table n {obj;cloexec};
  note "install" [n];
  n

let new_thread ?(tid=61) p ctx =
  let th = {tid;proc=p;ctx;clear_tid=0;alive=true;sigmask=0;
    altstack=(0,0,0);pending=[];interrupt=None} in
  p.process_state <- Process.with_threads p.process_state [th];
  note "new_thread" [tid;ctx];
  th

let thread_exit th = note "thread_exit" [th.tid]
let proc_exit p code = note "proc_exit" [p.process_state.Process.proc_pid;code]
let active_thread = ref None
let received_args = ref None
let execute_result = ref (Lwt.return 0)
let do_execve th path argv env =
  active_thread := Some th; received_args := Some (path,argv,env);
  !execute_result

let wait_result : proc Process_calls.reply Lwt.t ref = ref (Lwt.return `Dead)
let wait_until ?deadline th condition =
  note "wait" [th.tid;Option.value ~default:(-1) deadline];
  ignore (condition ());
  !wait_result

let spawn_thread th = active_thread := Some th; note "spawn.direct" [th.tid]
let spawn_thread_ref = ref (fun th -> note "spawn.initial" [th.tid])

let pending_logs = ref []
let rendered_logs = ref []
module Log = struct
  let defer level body =
    let render () =
      body (fun ?header:_ ?tags:_ fmt ->
        Format.kasprintf (fun line -> rendered_logs := (level,line) :: !rendered_logs) fmt)
    in
    pending_logs := render :: !pending_logs

  let err body = defer "error" body
  let info body = defer "info" body
end
module Guest = struct
  include Guest
  let cstring_array value = note "array" [value]; [string_of_int value]
  let ctx_new () = note "new_ctx" []; 73
end
