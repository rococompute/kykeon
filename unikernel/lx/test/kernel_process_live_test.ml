open Kernel_objects.Layout
open Kernel_proc_layout.Layout
module O = Kernel_process_live_frozen
module C = Kernel_process_calls
module N = C.NativeBindings
module S = C.SelectionBindings
module R = C.ReapingBindings
module I = C.InitializationBindings
module P = Kernel_process

let require message passed = if not passed then failwith message
let text label = Bytes.to_string (Bytes.of_string label)

let checked =
  Kernel_process_live.build_effects O.procs O.spawn_thread_ref O.console_tty O.init_pid O.trace O.init_exit
    O.Log.err O.Log.info O.Guest.set_u32 O.Guest.cstring_array O.thread_exit O.proc_exit O.do_execve O.wait_until
    O.new_proc O.mkobj O.install_fd O.Guest.ctx_new O.new_thread

let events () = let result = List.rev !(O.events) in O.events := []; result
let render () =
  let renderers = List.rev !(O.pending_logs) in
  O.pending_logs := [];
  List.iter (fun render -> render ()) renderers

let[@inline never] queue_borrowed_log effects =
  let proc = {process_state=P.initial 514 None (Hashtbl.create 2) (Hashtbl.create 2)} in
  let value = text "borrowed log payload" in
  let owner = Weak.create 1 and payload = Weak.create 1 in
  Weak.set owner 0 (Some proc);
  Weak.set payload 0 (Some value);
  effects.N.log proc "late" [value];
  owner,payload

let check_effects factory =
  let p = O.new_proc () in
  let th = O.new_thread ~tid:87 p 73 in
  ignore (events ());
  let arg i = i+19 and path _ = text "path" in
  let effects = factory ~arg ~path in
  require "raw argument and init exit identities"
    (effects.N.arg==arg && effects.N.path==path && effects.N.initialization.I.exited==O.init_exit);
  require "actual thread object and process list"
    (effects.N.owner th==p && effects.N.tid th=87 && effects.N.threads p==p.process_state.P.proc_threads);
  effects.N.clear_tid th 314;
  require "thread mutation is on original owner" (th.clear_tid=314);
  let selection = effects.N.selection and reaping = effects.N.reaping in
  let get = selection.S.field p in
  let old_fds = p.process_state.P.proc_fds in
  let old_threads = p.process_state.P.proc_threads in
  p.process_state <- {p.process_state with P.proc_pid=101; proc_ppid=87; proc_pgid=79; proc_status=Some 17};
  require "partial field getter sees current state"
    (get C.Process_pid=101 && get C.Process_ppid=87 && get C.Process_pgid=79 &&
     reaping.R.status p=Some 17 && selection.S.status p=Some 17);
  effects.N.group p 80;
  require "group mutation sees the live process state" (get C.Process_pgid=80);
  effects.N.session p;
  require "session mutation still uses current pid" (get C.Process_pgid=101);
  let previous = effects.N.mask p 32 in
  require "umask updates state, returns the old word"
    (previous=0o22 && p.process_state.P.proc_umask=32);
  reaping.R.mark p;
  let directory = text "borrowed directory" in
  effects.N.cwd p directory;
  require "state updates retain real fds, threads and borrowed directory"
    (selection.S.reaped p && p.process_state.P.proc_cwd==directory &&
     p.process_state.P.proc_fds==old_fds && p.process_state.P.proc_threads==old_threads);
  let other = O.new_proc () in
  Hashtbl.replace O.procs 16 p; Hashtbl.replace O.procs 29 other;
  let calls = ref [] in
  let matching = selection.S.fold (fun found -> calls := found :: !calls; found==p) in
  require "native registry reads late values and yields borrowed members"
    (List.exists (fun value -> value==p) !calls &&
     match matching with [value] -> value==p | _ -> false);
  require "descriptor table key returns exact process" (Option.get (effects.N.lookup 29)==other);
  reaping.R.remove 29;
  require "reaper removes actual registry entry" (effects.N.lookup 29=None);
  let trace = effects.N.trace in
  O.trace := true;
  require "trace uses live original cell" (trace ());
  O.trace := false;
  require "trace sees later cell update" (not (trace ()));
  O.spawn_thread_ref := (fun th -> O.note "spawn.replaced" [th.tid]);
  effects.N.initialization.I.spawn th;
  effects.N.init_pid 307;
  let tty = Tty.create () in
  effects.N.console tty;
  require "startup slot updates preserve originals" (!(O.init_pid)=307 && Option.get !(O.console_tty)==tty);
  require "console object keeps borrowed tty"
    (match (effects.N.object_new (Some tty)).k with Tty handle -> handle==tty | _ -> false);
  let wait, _ = Lwt.wait () in
  O.wait_result := wait;
  let condition () = Some p in
  require "wait aliases original promise" (effects.N.wait th condition==wait);
  require "spawn replacement is looked up only when invoked"
    (List.mem ("spawn.replaced",[87]) (events ()));
  O.rendered_logs := [];
  effects.N.log p "program" ["one";"two"];
  effects.N.initialization.I.log ["app"] 31;
  p.process_state <- {p.process_state with P.proc_pid=420};
  require "log provider defers reads and formatting" (!(O.rendered_logs)=[]);
  render ();
  require "late current pid, exact log format and order"
    (List.rev !(O.rendered_logs)=[("info","[420] execve program one two");("error","cannot execute app: errno 31")]);
  effects.N.initialization.I.log [] 7;
  require "missing argv faults only inside the actual logger"
    (try render (); false with Failure "hd" -> true | _ -> false);
  let owner,payload = queue_borrowed_log effects in
  Gc.full_major ();
  require "late logger retains borrowed owner and argv through callback"
    (Weak.check owner 0 && Weak.check payload 0);
  render ();
  Gc.full_major ();
  require "completed logger releases its borrowed owner and argv"
    (not (Weak.check owner 0) && not (Weak.check payload 0))

let check_start entry =
  Hashtbl.clear O.procs;
  O.events := [];
  O.active_thread := None;
  O.received_args := None;
  O.execute_result := Lwt.return 0;
  O.spawn_thread_ref := (fun _ -> failwith "startup used mutable spawn override");
  let path = text "/first" and cwd = text "/raw/../cwd" in
  let argv = [path;text "later"] and env = [text "X=3"] in
  let tty = Tty.create () in
  let partial = entry ~argv ~env in
  require "partial startup has no effects" (!(O.events)=[]);
  let result = partial ~cwd ~tty ~stdin_null:true in
  require "startup returns original init promise" (result==O.init_exit);
  let thread = Option.get !(O.active_thread) in
  require "startup installs original cwd, tty and pid"
    (thread.proc.process_state.P.proc_cwd==cwd && Option.get !(O.console_tty)==tty && !(O.init_pid)=61);
  let path',argv',env' = Option.get !(O.received_args) in
  require "startup preserves argv env and path identities" (path'==path && argv'==argv && env'==env);
  require "startup uses direct spawn and exact resource order"
    (events ()=[("new_process",[61]);("new_object",[0]);("install",[0]);("new_object",[1]);
     ("install",[1]);("new_object",[1]);("install",[2]);("new_ctx",[]);("new_thread",[61;73]);
     ("spawn.direct",[61])])

let () =
  check_effects O.process_call_effects;
  check_effects checked;
  check_start O.start_init;
  check_start (Kernel_process_live.start_init checked O.spawn_thread);
  let arg i = i and path _ = "path" in
  let allocated factory =
    let before = Gc.allocated_bytes () in
    for _ = 1 to 20000 do ignore (Sys.opaque_identity (factory ~arg ~path)) done;
    Gc.allocated_bytes () -. before
  in
  let baseline = allocated O.process_call_effects and soma = allocated checked in
  Printf.printf "Process-call dictionary construction allocated %.0f/%.0f bytes over 20000 calls, original/checked.\n"
    baseline soma;
  print_endline "PASS: checked live process callbacks preserve real state, startup aliases, late logs and promise identity."
