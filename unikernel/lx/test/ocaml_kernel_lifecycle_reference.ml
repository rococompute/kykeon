(* Lifecycle policies frozen at 0eb5612; only primitive operations instrumented. *)
module Process=Kernel_process
exception Fault
let events : (string*int list*int option)list ref=ref []
let failure=ref None
let index=ref 0
let translation=ref None
let after_write=ref(fun()->())
let after_pending=ref(fun()->())
let after_wake=ref(fun()->())
let emit name values=events:=(name,values,!translation)::!events;let at= !index in incr index;if Some at= !failure then raise Fault
let woken=ref []
type 'a waiter={wid:int;deliver:'a->unit}
module Lwt=struct
 type 'a u='a waiter
 let wakeup_later u value=emit "wake" [u.wid];if List.mem u.wid !woken then failwith "already woken";
   woken:=u.wid::!woken;u.deliver value;(!after_wake)()
end
type fd={obj:int}
type proc={mutable process_state:((int,fd)Hashtbl.t,thread,unit waiter,int,unit,(int,string)Hashtbl.t)Process.process_state}
and thread={tid:int;mutable proc:proc;mutable clear_tid:int;mutable alive:bool;mutable sigmask:int;mutable pending:int list;mutable interrupt:(unit->unit)option}
module Hashtbl=struct
 let find_opt h key=emit "lookup" [key];Stdlib.Hashtbl.find_opt h key
 let replace h key value=emit "store" [key];Stdlib.Hashtbl.replace h key value
 let remove h key=emit "remove" [key];Stdlib.Hashtbl.remove h key
 let iter f h=emit "iterate" [];Stdlib.Hashtbl.iter f h
 let reset h=emit "reset" [];Stdlib.Hashtbl.reset h
end
module Guest=struct
 let tr address=emit "translate" [address];address+Option.value ~default:0 !translation
 let set_u32 address value=emit "write32" [address;address+Option.value ~default:0 !translation;value];(!after_write)()
 let with_space space f=
   let saved= !translation in emit "space-enter" [Option.value ~default:0 space];translation:=space;
   Fun.protect f ~finally:(fun()->translation:=saved;events:=("space-leave",[],saved)::!events)
end
let procs:(int,proc)Stdlib.Hashtbl.t=Stdlib.Hashtbl.create 16
let futexes:(int,(thread*unit waiter)list)Stdlib.Hashtbl.t=Stdlib.Hashtbl.create 16
let init_pid=ref 1
let init_exit_u={wid=9000;deliver=(fun status->emit "init-status" [status])}
let closed=ref []
let notify()=emit "notify" []
let obj_close o=emit "close" [o];closed:=o::!closed;notify()
let release_all p=emit "release-maps" [p.process_state.Process.proc_pid];p.process_state<-Process.with_maps p.process_state []
let leave_fixed p=emit "leave-images" [p.process_state.Process.proc_pid];p.process_state<-Process.with_fixed p.process_state []
let drop_space p=emit "drop-space" [p.process_state.Process.proc_pid];
 p.process_state<-Process.with_hvm p.process_state None;
 p.process_state<-Process.with_owned_space p.process_state None;
 p.process_state<-Process.with_space p.process_state 0;
 p.process_state<-Process.with_gspace p.process_state None
let set_threads p value=emit "threads" (p.process_state.Process.proc_pid::List.map(fun t->t.tid)value);p.process_state<-Process.with_threads p.process_state value
let set_vfork_waiter p value=emit "vfork-clear" [p.process_state.Process.proc_pid];p.process_state<-Process.with_vfork_waiter p.process_state value
let set_status p value=emit "status" [p.process_state.Process.proc_pid;Option.get value];p.process_state<-Process.with_status p.process_state value
let set_ppid p value=emit "parent" [p.process_state.Process.proc_pid;value];p.process_state<-Process.with_ppid p.process_state value
let set_alive t value=emit "alive" [t.tid;Bool.to_int value];t.alive<-value
let set_pending t value=emit "pending" (t.tid::value);t.pending<-value;(!after_pending)()
let futex_wake addr n =
  let addr = Guest.tr addr in
  match Hashtbl.find_opt futexes addr with
  | None -> 0
  | Some ws ->
      let rec go k = function
        | [] -> ([], k)
        | ws when k >= n -> (ws, k)
        | (_, u) :: r -> Lwt.wakeup_later u (); go (k + 1) r
      in
      let rest, woke = go 0 (List.rev ws) in
      if rest = [] then Hashtbl.remove futexes addr else Hashtbl.replace futexes addr (List.rev rest);
      woke

let thread_exit th =
  if th.alive then begin
    set_alive th false;
    if th.clear_tid <> 0 then begin
      Guest.set_u32 th.clear_tid 0;
      ignore (futex_wake th.clear_tid max_int)
    end;
    (let __kykeon_process_value = (List.filter (fun t -> t != th) (th.proc).process_state.Process.proc_threads) in let __kykeon_process_target = (th.proc) in set_threads __kykeon_process_target __kykeon_process_value)
  end

let release_vfork p =
  match (p).process_state.Process.proc_vfork_waiter with
  | Some u -> (let __kykeon_process_value = (None) in let __kykeon_process_target = (p) in set_vfork_waiter __kykeon_process_target __kykeon_process_value); Lwt.wakeup_later u ()
  | None -> ()

let proc_exit p status =
  if (p).process_state.Process.proc_status = None then begin
    (* may run on behalf of another process (kill): use p's translation *)
    Guest.with_space (p).process_state.Process.proc_gspace (fun () -> List.iter thread_exit (p).process_state.Process.proc_threads);
    (let __kykeon_process_value = (Some status) in let __kykeon_process_target = (p) in set_status __kykeon_process_target __kykeon_process_value);
    Hashtbl.iter (fun _ f -> obj_close f.obj) (p).process_state.Process.proc_fds;
    Hashtbl.reset (p).process_state.Process.proc_fds;
    release_all p;
    leave_fixed p;
    drop_space p;
    release_vfork p;
    (* reparent children to init *)
    Hashtbl.iter (fun _ c -> if (c).process_state.Process.proc_ppid = (p).process_state.Process.proc_pid then (let __kykeon_process_value = (!init_pid) in let __kykeon_process_target = (c) in set_ppid __kykeon_process_target __kykeon_process_value)) procs;
    if (p).process_state.Process.proc_pid = !init_pid then Lwt.wakeup_later init_exit_u status;
    (* SIGCHLD to a parent that handles it (Bun and tokio reap children from
       their handlers); a thread that does not block it, woken if blocked *)
    (match Hashtbl.find_opt procs (p).process_state.Process.proc_ppid with
    | Some q when (q).process_state.Process.proc_status = None -> (
        let handler = match Hashtbl.find_opt (q).process_state.Process.proc_sigact 17 with Some s when String.length s >= 8 -> String.get_int64_le s 0 | _ -> 0L in
        if Int64.compare handler 1L > 0 then
          let open_ t = t.sigmask land (1 lsl 16) = 0 in
          match (match List.find_opt open_ (q).process_state.Process.proc_threads with Some t -> Some t | None -> List.nth_opt (q).process_state.Process.proc_threads 0) with
          | Some t ->
              if not (List.mem 17 t.pending) then set_pending t (t.pending @ [ 17 ]);
              (match t.interrupt with Some f when open_ t -> f () | _ -> ())
          | None -> ())
    | _ -> ());
    notify ()
  end

