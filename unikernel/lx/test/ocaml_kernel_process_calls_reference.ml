(* Frozen Sys_execve..Sys_prctl and start_init from 3da02e3 kernel.ml.
   Only primitive instrumentation/fake resources replace native effects. *)
open Lwt.Infix
module S=Kernel_process_calls
exception Fault of int
exception Harness_failure of string
let harness_failure message=raise(Harness_failure message)
let context= Lwt.new_key()
type event=string*int list*string list*string option
let events:event list ref=ref[]
let index=ref 0
let fault_at=ref None
let fault:exn ref=ref(Fault 0)
let hook:(string->unit)ref=ref(fun _->())
let emit ?(text=[])name values=
 events:=(name,values,text,Lwt.get context)::!events;
 let position= !index in incr index;
 if Some position= !fault_at then raise !fault;
 !hook name
module Process=struct
 type 't state={proc_pid:int;proc_ppid:int;proc_pgid:int;proc_reaped:bool;proc_status:int option;proc_umask:int;proc_threads:'t list;proc_cwd:string}
 let with_reaped s value={s with proc_reaped=value}
 let with_pgid s value={s with proc_pgid=value}
 let with_cwd s value={s with proc_cwd=value}
 let select_pid pid argument=if argument=0 then pid else argument
 let select_group pid group=if group=0 then pid else group
 let create_session s={s with proc_pgid=s.proc_pid}
 let set_umask s value={s with proc_umask=value land 0o777},s.proc_umask
end
type proc={id:int;mutable process_state:thread Process.state;mutable fds:int list}
and thread={tid:int;mutable proc:proc;ctx:int;mutable clear_tid:int}
let procs:(int,proc)Hashtbl.t=Hashtbl.create 16
let current:thread option ref=ref None
let trace=ref false
let logging=ref true
let init_pid=ref 0
let console_tty:int option ref=ref None
let init_exit=ref(Lwt.return 77)
let get_pid p=emit"pid"[p.id];p.process_state.Process.proc_pid
let get_ppid p=emit"ppid"[p.id];p.process_state.Process.proc_ppid
let get_pgid p=emit"pgid"[p.id];p.process_state.Process.proc_pgid
let get_reaped p=emit"reaped"[p.id];p.process_state.Process.proc_reaped
let get_status p=emit"status"[p.id];p.process_state.Process.proc_status
let get_threads p=emit"threads"[p.id];p.process_state.Process.proc_threads
let get_owner t=emit"owner"[t.tid];t.proc
let get_tid t=emit"tid"[t.tid];t.tid
let set_tid t address=emit"clear_tid"[t.tid;address];t.clear_tid<-address
let mark p=emit"mark"[p.id];p.process_state<-Process.with_reaped p.process_state true
let set_group p value=emit"group"[p.id;value];p.process_state<-Process.with_pgid p.process_state value
let session p=emit"session"[p.id];p.process_state<-Process.create_session p.process_state
let mask p value=emit"mask"[p.id;value];let s,old=Process.set_umask p.process_state value in p.process_state<-s;old
let cwd p value=emit~text:[value]"cwd"[p.id];p.process_state<-Process.with_cwd p.process_state value
let find pid=emit"lookup"[pid];Hashtbl.find_opt procs pid
let remove pid=emit"remove"[pid];Hashtbl.remove procs pid
let fold predicate=emit"fold"[];Hashtbl.fold(fun _ c acc->if predicate c then c::acc else acc)procs[]
let args=Array.make 6 0
let a i=emit"arg"[i];args.(i)
let path_arg i=emit"path"[i];"/bin/program"
let arrays:(int,string list)Hashtbl.t=Hashtbl.create 4
module Guest=struct
 let memory:(int,int)Hashtbl.t=Hashtbl.create 8
 let cstring_array address=emit"array"[address];Option.value(Hashtbl.find_opt arrays address)~default:[]
 let set_u32 address value=emit"store"[address;value];Hashtbl.replace memory address value
 let ctx_new()=emit"context"[];53
end
let get_trace()=emit"trace"[];!trace
let log name body=emit name[];if !logging then body()
let log_exec p path argv=log"log.info"(fun()->let joined=String.concat" "argv in emit~text:[joined;path]"log.message"[get_pid p])
let log_init argv errno=log"log.err"(fun()->let path=List.hd argv in emit~text:[path]"log.message"[errno])
let thread_exit t=emit"thread_exit"[t.tid];let p=t.proc in p.process_state<-{p.process_state with Process.proc_threads=List.filter(fun q->q!=t)p.process_state.proc_threads}
let proc_exit p status=emit"exit"[p.id;status];p.process_state<-{p.process_state with Process.proc_status=Some status}
let next_pid=ref 20
let new_proc()=emit"new"[];incr next_pid;let p={id= !next_pid;process_state={Process.proc_pid= !next_pid;proc_ppid=0;proc_pgid= !next_pid;proc_reaped=false;proc_status=None;proc_umask=0o22;proc_threads=[];proc_cwd="/"};fds=[]}in Hashtbl.replace procs !next_pid p;p
let new_thread ~tid p ctx=emit"thread"[p.id;tid;ctx];let th={tid;proc=p;ctx;clear_tid=0}in p.process_state<-{p.process_state with Process.proc_threads=th::p.process_state.proc_threads};current:=Some th;th
let console tty=emit"console"[tty];console_tty:=Some tty
let set_init_pid pid=emit"init_pid"[pid];init_pid:=pid
let object_serial=ref 0
let object_new tty=emit"object"[Option.value tty~default:(-1)];incr object_serial;!object_serial
let install p obj=emit"install"[p.id;obj];p.fds<-p.fds@[obj]
let spawn_thread th=emit"spawn"[th.tid]
type delivery=Now|Later|Reject|Throw
let exec_mode=ref Now
let wait_mode=ref Now
let exec_result=ref 0
let wait_result=ref 0
let queue:(string*(unit->unit))list ref=ref[]
let enqueue name resolve=queue:= !queue@[name,resolve]
let promise name mode value=
 match mode with
 |Throw->raise(Fault 900)|Reject->Lwt.fail(Fault 901)|Now->Lwt.return(value())
 |Later->let promise,resolver=Lwt.task()in enqueue name(fun()->if Lwt.is_sleeping promise then Lwt.wakeup resolver(value()));promise
let do_execve th path argv env=emit~text:(path::argv@env)"exec"[th.tid];promise"exec" !exec_mode(fun()-> !exec_result)
let wait_until th condition=
 emit"wait"[th.tid];
 let respond()=emit"wait.resume"[th.tid];if !wait_result=1 then `Intr else if !wait_result=2 then `Dead else if !wait_result=3 then `Timeout else match condition()with Some child->`Ok child|None->`Intr in
 match !wait_mode with Later->let gate=promise"wait" Later(fun()->())in gate >|=fun()->respond()|mode->promise"wait" mode respond
let s32 value=Int64.to_int(Int64.shift_right(Int64.shift_left(Int64.of_int value)32)32)
let ret=Lwt.return
let echild=10 and eintr=4 and esrch=3 and einval=22

let run call th p = match call with
  | S.Call_execve ->
      let path = path_arg 0 and argv = Guest.cstring_array (a 1) and env = Guest.cstring_array (a 2) in
      if get_trace() then log_exec p path argv;
      do_execve th path argv env >|= fun r -> if r = 0 then min_int else r
  | S.Call_exit ->
      thread_exit th;
      if (get_threads (get_owner th)) = [] then proc_exit (get_owner th) ((a 0 land 0xff) lsl 8);
      ret min_int
  | S.Call_exit_group -> proc_exit p ((a 0 land 0xff) lsl 8); ret min_int
  | S.Call_wait4 -> (
      let want = s32 (a 0) and status = a 1 and opts = a 2 in
      let mine c = (get_ppid c) = (get_pid p) && not (get_reaped c) && (want = -1 || want = (get_pid c) || (want = 0 && (get_pgid c) = (get_pgid p)) || (want < -1 && (get_pgid c) = -want)) in
      let children () = fold mine in
      if children () = [] then ret (-echild)
      else
        let find () = List.find_opt (fun c -> (get_status c) <> None) (children ()) in
        let reap c =
          mark c;
          remove (get_pid c);
          if status <> 0 then Guest.set_u32 status (Option.get (get_status c));
          (get_pid c)
        in
        match find () with
        | Some c -> ret (reap c)
        | None when opts land 1 <> 0 -> ret 0
        | None -> (
            wait_until th find >>= function `Ok c -> ret (reap c) | _ -> ret (-eintr)))
  | S.Call_set_tid -> set_tid th (a 0); ret (get_tid th)
  | S.Call_getpid -> ret (get_pid p)
  | S.Call_getppid -> ret (get_ppid p)
  | S.Call_gettid -> ret (get_tid th)
  | S.Call_getresid -> List.iter (fun i -> if a i <> 0 then Guest.set_u32 (a i) 1000) [ 0; 1; 2 ]; ret 0
  | S.Call_getgroups -> if a 0 > 0 then Guest.set_u32 (a 1) 1000; ret 1
  | S.Call_setpgid ->
      let pid = Process.select_pid (get_pid p) (a 0) in
      (match find pid with
      | Some q -> set_group q (Process.select_group pid (a 1)); ret 0
      | None -> ret (-esrch))
  | S.Call_getpgid ->
      (match find (Process.select_pid (get_pid p) (a 0)) with
      | Some q -> ret (get_pgid q) | None -> ret (-esrch))
  | S.Call_setsid -> session p; ret (get_pid p)
  | S.Call_umask ->
      ret (mask p (a 0))
  | S.Call_prctl -> (match a 0 with 15 | 16 | 38 | 4 | 3 | 36 | 1 | 59 | 0x53564d41 -> ret 0 | _ -> ret (-einval))

let set_cwd=cwd
let start_init ~argv ~env ~cwd ~tty ~stdin_null =
  (* The native global is an immutable promise. Fixture replacement is only
     a setup operation; each invocation keeps its original promise alias. *)
  let exited = !init_exit in
  console tty;
  let p = new_proc () in
  set_init_pid (get_pid p);
  set_cwd p cwd;
  let o () = object_new (Some tty) in
  ignore (install p (if stdin_null then object_new None else o ()));
  ignore (install p (o ()));
  ignore (install p (o ()));
  let th = new_thread ~tid:(get_pid p) p (Guest.ctx_new ()) in
  do_execve th (List.hd argv) argv env >>= fun r ->
  if r < 0 then begin
    log_init argv (-r);
    Lwt.return (127 lsl 8)
  end
  else begin
    if (get_threads p) <> [] then spawn_thread th;
    exited
  end

(* Unwrapped native bodies parameterize only guest argument providers. They
   expose provider lifetimes without retaining an artificial effects facade. *)
let raw_execve a path_arg th p =
      let path = path_arg 0 and argv = Guest.cstring_array (a 1) and env = Guest.cstring_array (a 2) in
      if get_trace() then log_exec p path argv;
      do_execve th path argv env >|= fun r -> if r = 0 then min_int else r

let raw_wait4 a th p = (
      let want = s32 (a 0) and status = a 1 and opts = a 2 in
      let mine c = (get_ppid c) = (get_pid p) && not (get_reaped c) && (want = -1 || want = (get_pid c) || (want = 0 && (get_pgid c) = (get_pgid p)) || (want < -1 && (get_pgid c) = -want)) in
      let children () = fold mine in
      if children () = [] then ret (-echild)
      else
        let find () = List.find_opt (fun c -> (get_status c) <> None) (children ()) in
        let reap c =
          mark c;
          remove (get_pid c);
          if status <> 0 then Guest.set_u32 status (Option.get (get_status c));
          (get_pid c)
        in
        match find () with
        | Some c -> ret (reap c)
        | None when opts land 1 <> 0 -> ret 0
        | None -> (
            wait_until th find >>= function `Ok c -> ret (reap c) | _ -> ret (-eintr)))

