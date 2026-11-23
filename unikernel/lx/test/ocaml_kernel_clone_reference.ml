(* Clone policy frozen at caa504f; resource/machine primitives instrumented. *)
module Process=Kernel_process
module Real_lwt=Lwt
exception Fault
let scope_key=Real_lwt.new_key()
let events : (string*int list*string list*int option)list ref=ref []
let failure=ref None
let index=ref 0
let hook=ref(fun _->())
let emit name values strings=events:=(name,values,strings,Real_lwt.get scope_key)::!events;
 let at= !index in incr index;if Some at= !failure then raise Fault;(!hook)name
module Memory=struct type high={space_cow:int*int;space_parent_pages:int option}end
module Guest=struct
 type ctx={id:int;registers:int array}
 type space={lo:int;hi:int}
 let r_sp=31 and r_tpidr=34
 let ctx_copy c=emit "context.copy" [c.id][];{id=c.id+10;registers=Array.copy c.registers}
 let set c index value=emit "register" [c.id;index;value][];c.registers.(index)<-value
 let get c index=emit "register.read" [c.id;index][];c.registers.(index)
 let set_u32 address value=emit "write32" [address;value][]
 let peek address length=emit "peek" [address;length][];Printf.sprintf "saved:%d:%d\000\255"address length
 let poke address data=emit "poke" [address][data]
end
type promise={qid:int;promise:unit Real_lwt.t;resolver:unit Real_lwt.u}
module Lwt=struct
 let return=Real_lwt.return
 let next=ref 0
 let pending=ref []
 let wait()=incr next;emit "wait.create" [!next][];let promise,resolver=Real_lwt.wait()in
  let q={qid= !next;promise;resolver}in pending:=q::!pending;q,q
 module Infix=struct let(>|=)q f=emit "await" [q.qid][];Real_lwt.map f q.promise end
end
open Lwt.Infix
type obj={oid:int;mutable refs:int}
type fd={obj:obj;cloexec:bool}
type hvm={high_state:Memory.high}
type proc={mutable process_state:((int,fd)Hashtbl.t,thread,promise,Guest.space,hvm,unit)Process.process_state}
and thread={mutable tid:int;mutable proc:proc;ctx:Guest.ctx;mutable sigmask:int;mutable altstack:int*int*int;mutable clear_tid:int}
let processes:proc list ref=ref []
let threads:thread list ref=ref []
let next=ref 100
let cow_reply=ref false
let spawn_immediate=ref false
let spawn_fails=ref false
let ids_after_spawn=ref false
let set_exe p value=emit "exe" [p.process_state.Process.proc_pid][value];p.process_state<-Process.with_exe p.process_state value
let set_cmdline p value=emit "cmdline" [p.process_state.Process.proc_pid]value;p.process_state<-Process.with_cmdline p.process_state value
let set_env p value=emit "env" [p.process_state.Process.proc_pid]value;p.process_state<-Process.with_env p.process_state value
let set_umask p value=emit "umask" [p.process_state.Process.proc_pid;value][];p.process_state<-Process.with_umask p.process_state value
let set_brk_lo p value=emit "brk.low" [p.process_state.Process.proc_pid;value][];p.process_state<-Process.with_brk_lo p.process_state value
let set_brk p value=emit "brk" [p.process_state.Process.proc_pid;value][];p.process_state<-Process.with_brk p.process_state value
let set_brk_hi p value=emit "brk.high" [p.process_state.Process.proc_pid;value][];p.process_state<-Process.with_brk_hi p.process_state value
let set_vfork_waiter p value=emit "wait.store" [p.process_state.Process.proc_pid;(Option.get value).qid][];p.process_state<-Process.with_vfork_waiter p.process_state value
let set_mask t value=emit "mask" [t.tid;value][];t.sigmask<-value
let set_altstack t(a,b,c)=emit "altstack" [t.tid;a;b;c][];t.altstack<-(a,b,c)
let set_clear t value=emit "clear-tid" [t.tid;value][];t.clear_tid<-value
let new_proc ~parent ()=
 let pid= !next in incr next;emit "process.new" [pid][];
 let p={process_state=Process.initial pid(Some parent.process_state)(Hashtbl.create 8)()}in processes:=p::!processes;p
let new_thread ?tid p (ctx:Guest.ctx)=
 let tid=match tid with Some v->v|None->let v= !next in incr next;v in emit "thread.new" [p.process_state.Process.proc_pid;tid;ctx.id][];
 let t={tid;proc=p;ctx;sigmask=0;altstack=(0,2,0);clear_tid=0}in
 p.process_state<-Process.with_threads p.process_state(t::p.process_state.Process.proc_threads);threads:=t::!threads;t
let release p=
 match p.process_state.Process.proc_vfork_waiter with None->()|Some q->
  emit "release" [p.process_state.Process.proc_pid;q.qid][];
  p.process_state<-Process.with_vfork_waiter p.process_state None;
  if Real_lwt.is_sleeping q.promise then if !spawn_fails then Real_lwt.wakeup_later_exn q.resolver Fault else Real_lwt.wakeup_later q.resolver ()
let spawn_thread_ref=ref(fun t->emit "spawn" [t.tid][];
 if !ids_after_spawn then(t.tid<-t.tid+7;t.proc.process_state<-{t.proc.process_state with Process.proc_pid=t.proc.process_state.Process.proc_pid+11});
 if !spawn_immediate then release t.proc)
module Descriptor=struct let copy_entry n fd=n,fd end
let fd_effects p=p
module Descriptor_runtime=struct
 let perform p(n,fd)=emit "fd.open" [fd.obj.oid][];fd.obj.refs<-fd.obj.refs+1;
  emit "fd.copy" [n;fd.obj.oid;Bool.to_int fd.cloexec][];Hashtbl.replace p.process_state.Process.proc_fds n {obj=fd.obj;cloexec=fd.cloexec}
end
module Hashtbl=struct include Hashtbl let iter f h=emit "fds.iterate" [][];iter f h end
let make_cow_child ~parent p=emit "cow.make" [parent.process_state.Process.proc_pid;p.process_state.Process.proc_pid][];
 if !cow_reply then begin p.process_state<-Process.with_space p.process_state 919;
 p.process_state<-Process.with_hvm p.process_state(Some{high_state={Memory.space_cow=(17,29);space_parent_pages=Some 19}})end;
 !cow_reply
let clone_vm = 0x100 and clone_files = 0x400 and clone_vfork = 0x4000 and clone_thread = 0x10000
and clone_settls = 0x80000 and clone_parent_settid = 0x100000
and clone_child_cleartid = 0x200000 and clone_child_settid = 0x1000000

let do_clone th flags newsp ptid tls ctid =
  let parent = th.proc in
  let ctx = Guest.ctx_copy th.ctx in
  Guest.set ctx 0 0;
  if newsp <> 0 then Guest.set ctx Guest.r_sp newsp;
  if flags land clone_settls <> 0 then Guest.set ctx Guest.r_tpidr tls;
  if flags land clone_thread <> 0 then begin
    let t = new_thread parent ctx in
    set_mask t th.sigmask;
    if flags land clone_parent_settid <> 0 then Guest.set_u32 ptid t.tid;
    if flags land clone_child_settid <> 0 then Guest.set_u32 ctid t.tid;
    if flags land clone_child_cleartid <> 0 then set_clear t ctid;
    !spawn_thread_ref t;
    Lwt.return t.tid
  end
  else begin
    (* A new process in the same address space.  With CLONE_VM|CLONE_VFORK
       (posix_spawn) that is exactly right.  A plain fork is treated like
       vfork; see docs/DESIGN.md. *)
    let p = new_proc ~parent () in
    (let __kykeon_process_value = ((parent).process_state.Process.proc_exe) in let __kykeon_process_target = (p) in set_exe __kykeon_process_target __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_cmdline) in let __kykeon_process_target = (p) in set_cmdline __kykeon_process_target __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_env) in let __kykeon_process_target = (p) in set_env __kykeon_process_target __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_umask) in let __kykeon_process_target = (p) in set_umask __kykeon_process_target __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_brk_lo) in let __kykeon_process_target = (p) in set_brk_lo __kykeon_process_target __kykeon_process_value); (let __kykeon_process_value = ((parent).process_state.Process.proc_brk) in let __kykeon_process_target = (p) in set_brk __kykeon_process_target __kykeon_process_value); (let __kykeon_process_value = ((parent).process_state.Process.proc_brk_hi) in let __kykeon_process_target = (p) in set_brk_hi __kykeon_process_target __kykeon_process_value);
    Hashtbl.iter (fun n f -> Descriptor_runtime.perform (fd_effects p) (Descriptor.copy_entry n f)) (parent).process_state.Process.proc_fds;
    let t = new_thread ~tid:(p).process_state.Process.proc_pid p ctx in
    set_mask t th.sigmask;
    if flags land clone_vm = 0 || flags land clone_vfork <> 0 then set_altstack t th.altstack;
    if flags land clone_parent_settid <> 0 then Guest.set_u32 ptid (p).process_state.Process.proc_pid;
    if flags land clone_child_settid <> 0 then Guest.set_u32 ctid (p).process_state.Process.proc_pid;
    if flags land clone_child_cleartid <> 0 then set_clear t ctid;
    (* Without CLONE_VM the child would need its own copy of memory; we run it
       vfork-style and save/restore the parent's stack page range so that the
       child's writes to the shared stack do not corrupt the parent. *)
    let cow_ok =
      match ((parent).process_state.Process.proc_hvm, (parent).process_state.Process.proc_gspace) with
      | None, _ -> (parent).process_state.Process.proc_space = 0
      | Some ph, Some g -> g.Guest.lo = g.Guest.hi && (ph).high_state.Memory.space_cow = (0, 0) && (ph).high_state.Memory.space_parent_pages = None (* no private remap *)
      | Some _, None -> false
    in
    let cow = flags land clone_vm = 0 && cow_ok && make_cow_child ~parent p in
    let saved =
      if flags land clone_vm = 0 && not cow then begin
        let sp = Guest.get th.ctx Guest.r_sp in
        let stack = List.find_opt (fun (s, n) -> sp >= s && sp < s + n) (parent).process_state.Process.proc_maps in
        match stack with
        | Some (s, n) -> let lo = max s (sp - 4096) in Some (lo, Guest.peek lo (s + n - lo))
        | None -> None
      end
      else None
    in
    let waiter, u = Lwt.wait () in
    (let __kykeon_process_value = (Some u) in let __kykeon_process_target = (p) in set_vfork_waiter __kykeon_process_target __kykeon_process_value);
    !spawn_thread_ref t;
    if flags land (clone_vfork lor clone_vm) <> 0 || saved <> None then
      waiter >|= fun () ->
      (match saved with Some (lo, data) -> Guest.poke lo data | None -> ());
      (p).process_state.Process.proc_pid
    else Lwt.return (p).process_state.Process.proc_pid
  end

