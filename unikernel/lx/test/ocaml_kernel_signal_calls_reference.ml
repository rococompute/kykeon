(* Signal syscall bodies frozen from 8b80d9c. Only resource operations and
   mutable-field accesses are instrumented; policy remains original. *)
open Lwt.Infix
module D=Kernel_syscall
module Policy=Kernel_policy
exception Harness_failure of string
exception Foreign of int
let scope=Lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let fault_at=ref None and index=ref 0
let fault:exn ref=ref(Foreign 1)
let hook=ref(fun _->())
let emit name values texts=events:=(name,values,texts,Lwt.get scope)::!events;let at= !index in incr index;if Some at= !fault_at then raise !fault;(!hook)name
module Process=struct type 't state={proc_pid:int;proc_threads:'t list;proc_sigact:(int,string)Hashtbl.t}end
module Guest=struct
 exception Fault
 type ctx={id:int;regs:int array}
 let high_base=0x100000000
 let words:(int,int)Hashtbl.t=Hashtbl.create 8
 let bytes:(int,string)Hashtbl.t=Hashtbl.create 8
 let get ctx index=emit "register"[ctx.id;index][];ctx.regs.(index)
 let set ctx index value=emit "set_register"[ctx.id;index;value][];ctx.regs.(index)<-value
 let get_u32 address=emit "read32"[address][];Policy.u32(Option.value ~default:0(Hashtbl.find_opt words address))
 let get_u64 address=emit "read64"[address][];Option.value ~default:0(Hashtbl.find_opt words address)
 let set_u32 address value=emit "write32"[address;value][];Hashtbl.replace words address(Policy.u32 value)
 let set_u64 address value=emit "write64"[address;value][];Hashtbl.replace words address value
 let peek address length=emit "peek"[address;length][];Option.value ~default:(String.make length '\000')(Hashtbl.find_opt bytes address)
 let poke address data=emit "poke"[address][data];Hashtbl.replace bytes address data
 let memset address byte length=emit "zero"[address;byte;length][];Hashtbl.replace bytes address(String.make length(Char.chr byte))
end
type proc={mutable process_state:thread Process.state;mutable status:int option}
and thread={tid:int;mutable proc:proc;ctx:Guest.ctx;mutable sigmask:int;mutable altstack:int*int*int;mutable pending:int list;mutable interrupt:(unit->unit)option}
let procs:(int,proc)Hashtbl.t=Hashtbl.create 8
let get_pid p=emit "pid"[][];p.process_state.Process.proc_pid
let get_threads p=emit "threads"[][];p.process_state.Process.proc_threads
let get_tid t=emit "tid"[t.tid][];t.tid
let get_pending t=emit "pending"[t.tid][];t.pending
let set_pending t values=emit "pending_set"[t.tid;List.length values][];t.pending<-values
let append first second=emit "append"[List.length first;List.length second][];List.append first second
let filter keep values=emit "filter"[List.length values][];List.filter keep values
let get_interrupt t=emit "interrupt"[t.tid][];t.interrupt
let call_interrupt interrupt=emit "interrupt_call"[][];interrupt()
let interrupts=ref 0
let notify()=emit "notify"[][]
let proc_exit p status=emit "exit"[p.process_state.Process.proc_pid;status][];p.status<-Some status
let process_member pid=emit "process_member"[pid][];Hashtbl.mem procs pid
let process_find pid=emit "process_find"[pid][];Hashtbl.find_opt procs pid
let same first second=emit "same"[][];first==second
let tables:((int,string)Hashtbl.t*int)list ref=ref[]
let table_id table=match List.find_opt(fun(t,_)->t==table)!tables with Some(_,id)->id|None->let id=List.length !tables+1 in tables:=(table,id)::!tables;id
let lookup p number=emit "lookup"[table_id p.process_state.Process.proc_sigact;number][];Hashtbl.find_opt p.process_state.Process.proc_sigact number
let replace p number bytes=emit "replace"[table_id p.process_state.Process.proc_sigact;number][bytes];Hashtbl.replace p.process_state.Process.proc_sigact number bytes
module Mem=struct let hi=ref 0x100000 let get_hi()=emit "hi"[][];!hi end
let get_mask t=emit "mask"[t.tid][];t.sigmask
let set_mask t mask=emit "mask_set"[t.tid;mask][];t.sigmask<-mask
let get_stack t=emit "stack"[t.tid][];t.altstack
let set_stack t stack=let pointer,flags,size=stack in emit "stack_set"[t.tid;pointer;flags;size][];t.altstack<-stack
let delivered=ref true
let frame_address=ref 0x5000
let deliver t number ~code ~addr=emit "deliver"[t.tid;number;code;addr;t.ctx.regs.(0);t.proc.process_state.Process.proc_pid][];
 if !delivered then(t.sigmask<-t.sigmask lor(1 lsl(number-1));t.ctx.regs.(2)<- !frame_address);!delivered
let sigreturn t=emit "sigreturn"[t.tid][];t.sigmask<-0x9876;t.ctx.regs.(0)<-0x8765
let timespecs:(int,int option)Hashtbl.t=Hashtbl.create 8
let ts_ns address=emit "timespec"[address][];Option.value ~default:None(Hashtbl.find_opt timespecs address)
type delivery=Now|Later|Failed of exn|Thrown of exn|Parked
let wait_mode=ref Now and sleep_mode=ref Now
let pending:(string*(unit->unit))list ref=ref[]
let dispatch mode label value=match mode with Now->Lwt.return value|Failed e->Lwt.fail e|Thrown e->raise e|Parked->fst(Lwt.wait())
 |Later->let p,u=Lwt.task()in Lwt.on_cancel p(fun()->emit(label^".cancel")[][]);pending:= !pending@[label,(fun()->if Lwt.is_sleeping p then Lwt.wakeup_later u value)];p
let wait_until t _condition=emit "wait"[t.tid][];dispatch !wait_mode "wait" `Intr
let sleep_ns duration=emit "sleep"[duration][];dispatch !sleep_mode "sleep"()
let reg t index=Guest.get t.ctx index
let ret=Lwt.return
let s32=Policy.s32
let esrch=3 and efault=14 and einval=22 and eintr=4 and eagain=11
module Dispatch=D

let syscall th kind=let p=th.proc in let a i=reg th i in match kind with
  | Dispatch.Sys_signal (is_tgkill, is_kill) -> (
      let pid, signo = if is_tgkill then (a 1, a 2) else (s32 (a 0), a 1) in
      if signo = 0 then ret (if process_member pid || List.exists (fun t -> (get_tid t) = pid) (get_threads p) then 0 else -esrch)
      else
        match process_find pid with
        | Some q when not(same q p) && List.mem signo [ 1; 2; 9; 15; 3; 6 ] ->
            (* no signal handlers in other processes: default action = terminate *)
            proc_exit q signo; ret 0
        | Some _ | None -> (
            (* queue for a thread of ours: the named one (tgkill/tkill) or any *)
            let target =
              if is_kill then (if pid = (get_pid p) || pid = 0 then List.nth_opt (List.rev (get_threads p)) 0 else None)
              else List.find_opt (fun t -> (get_tid t) = pid) (get_threads p)
            in
            match target with
            | Some t ->
                if not (List.mem signo (get_pending t)) then set_pending t (append (get_pending t) [ signo ]);
                (match get_interrupt t with Some f -> call_interrupt f | None -> ());
                notify ();
                ret 0
            | None -> ret (-esrch)))
  | Dispatch.Sys_sigaction ->
      let signo = a 0 in
      if a 2 <> 0 then (match lookup p signo with Some s -> Guest.poke (a 2) s | None -> Guest.memset (a 2) 0 32);
      if a 1 <> 0 then replace p signo (Guest.peek (a 1) 32);
      ret 0
  | Dispatch.Sys_invalid_sigprocmask ->
      (* an invalid how: Linux reads the set first, so EFAULT for an
         unreadable one, else EINVAL; libunwind probes addresses this way *)
      let addr = a 1 in
      ret (if addr <> 0 && (addr < 0x10000 || (addr >= Mem.get_hi () && addr < Guest.high_base)) then -efault else -einval)
  | Dispatch.Sys_sigprocmask ->
      if a 2 <> 0 then Guest.set_u64 (a 2) (get_mask th);
      if a 1 <> 0 then begin
        let s = Guest.get_u64 (a 1) in
        set_mask th (match a 0 with 0 -> (get_mask th) lor s | 1 -> (get_mask th) land lnot s | _ -> s)
      end;
      ret 0
  | Dispatch.Sys_sigaltstack ->
      let osp, ofl, osz = get_stack th in
      if a 1 <> 0 then (Guest.set_u64 (a 1) osp; Guest.set_u32 (a 1 + 8) ofl; Guest.set_u32 (a 1 + 12) 0; Guest.set_u64 (a 1 + 16) osz);
      if a 0 <> 0 then set_stack th (Guest.get_u64 (a 0), Guest.get_u32 (a 0 + 8), Guest.get_u64 (a 0 + 16));
      ret 0
  | Dispatch.Sys_sigsuspend -> (
      let old = get_mask th in
      set_mask th (Guest.get_u64 (a 0));
      wait_until th (fun () -> None) >|= fun _ ->
      (* deliver now, with the frame restoring the pre-suspend mask *)
      match List.find_opt (fun s -> (get_mask th) land (1 lsl (s - 1)) = 0 || s = 9) (get_pending th) with
      | Some signo ->
          set_pending th (filter (( <> ) signo) (get_pending th));
          Guest.set th.ctx 0 (-eintr);
          if deliver th signo ~code:(-6) ~addr:0 then begin
            Guest.set_u64 (Guest.get th.ctx 2 + 40) old;
            min_int
          end
          else (set_mask th old; -eintr)
      | None -> set_mask th old; -eintr)
  | Dispatch.Sys_sigpending -> Guest.set_u64 (a 0) 0; ret 0
  | Dispatch.Sys_sigtimedwait -> (match ts_ns (a 2) with Some t -> sleep_ns t >|= fun () -> -eagain | None -> sleep_ns 1_000_000_000 >|= fun () -> -eintr)
  | Dispatch.Sys_sigreturn -> sigreturn th; ret min_int
  |_->raise(Harness_failure"unsupported signal syscall in fixture")
