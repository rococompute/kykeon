(* dump/run/spawn_thread frozen from f9e41fe. Native contexts, translation,
   memory, dispatch and log primitives below are deterministic stand-ins. *)
open Lwt.Infix
exception Harness_failure of string
exception Foreign of int
let scope=Lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let fault_at=ref None and index=ref 0
let fault:exn ref=ref(Foreign 1)
let hook=ref(fun _->())
let emit name values texts=events:=(name,values,texts,Lwt.get scope)::!events;let at= !index in incr index;if Some at= !fault_at then raise !fault;(!hook)name
module Memory=struct type 'p state={space_cow:int*int;space_pages:'p}end
module Process=struct type 'h state={proc_pid:int;proc_gspace:int option;proc_space:int;proc_hvm:'h option}end
type hvm={hid:int;mutable high_state:(int,int)Hashtbl.t Memory.state}
type proc={mutable process_state:hvm Process.state;mutable status:int option}
type ctx={id:int;regs:int array}
type thread={tid:int;mutable proc:proc;ctx:ctx;mutable alive:bool;mutable pending:int list;mutable sigmask:int}
type frame={esr:int;far:int;pc:int;number:int;args:int*int*int;stop:bool}
let frames:frame list ref=ref[]
let current:thread option ref=ref None
let enters=ref 0
module Guest=struct
 exception Fault
 let high_base=0x100000000
 let r_pc=32 and r_esr=37 and r_far=38 and r_sp=31
 let get ctx index=emit "get"[ctx.id;index][];ctx.regs.(index)
 let set ctx index value=emit "set"[ctx.id;index;value][];ctx.regs.(index)<-value
 let enter_space ctx space=emit "enter"[ctx.id;space][];incr enters;
  match !frames with []->raise(Harness_failure"guest enter exhausted scripted frames")|frame::rest->frames:=rest;
   ctx.regs.(r_esr)<-frame.esr;ctx.regs.(r_far)<-frame.far;ctx.regs.(r_pc)<-frame.pc;ctx.regs.(8)<-frame.number;
   let a,b,c=frame.args in ctx.regs.(0)<-a;ctx.regs.(1)<-b;ctx.regs.(2)<-c;
   if frame.stop then(Option.get !current).alive<-false
 let with_space value body=emit "scope.enter"(match value with None->[]|Some n->[n])[];
  let result=Lwt.with_value scope value body in emit "scope.return"[][];result
 let console_write text=emit "console"[][text]
end
let get_alive thread=emit "alive"[thread.tid][];thread.alive
let has_pending thread=emit "pending"[thread.tid][];thread.pending<>[]
let get_gspace thread=emit "gspace"[thread.tid][];thread.proc.process_state.Process.proc_gspace
let get_space thread=emit "space"[thread.tid][];thread.proc.process_state.Process.proc_space
let get_pid thread=emit "pid"[thread.tid][];thread.proc.process_state.Process.proc_pid
let get_hvm thread=emit "hvm"[thread.tid][];thread.proc.process_state.Process.proc_hvm
let get_cow high=emit "cow"[high.hid][];high.high_state.Memory.space_cow
let has_page high address=emit "has_page"[high.hid;address][];Hashtbl.mem high.high_state.Memory.space_pages address
let get_mask thread=emit "mask"[thread.tid][];thread.sigmask
let init_pid=ref 7
let get_init_pid()=emit "init_pid"[][];!init_pid
let trace=ref false
let get_trace()=emit "trace"[][];!trace
let log_enabled=ref true
module Log=struct
 let err body=emit "log.err"[][];if !log_enabled then body(Printf.ksprintf(fun text->emit "log.text"[][text]))
 let info body=emit "log.info"[][];if !log_enabled then body(Printf.ksprintf(fun text->emit "log.text"[][text]))
end
let syscalls=ref 0
let increment()=emit "count"[][];incr syscalls
let delivered=ref true
let page_error:exn option ref=ref None
let pending_action=ref(fun (_:thread)->())
let deliver_pending thread=emit "deliver_pending"[thread.tid][];thread.pending<-[];(!pending_action)thread
let deliver thread signo ~code ~addr=emit "deliver"[thread.tid;signo;code;addr][];
 if !delivered then thread.ctx.regs.(Guest.r_pc)<-0x5550;!delivered
let hvm_page process address=emit "page"[process.process_state.Process.proc_pid;address][];
 match !page_error with Some error->raise error|None->match process.process_state.Process.proc_hvm with None->raise Guest.Fault|Some high->
 Hashtbl.replace high.high_state.Memory.space_pages(address land lnot 0xfff)address;address
let proc_exit process status=emit "exit"[process.process_state.Process.proc_pid;status][];process.status<-Some status;(Option.get !current).alive<-false
let pending:(string*(unit->unit))list ref=ref[]
type delivery=Now|Failed of exn|Thrown of exn|Later|Later_failed of exn|Parked
let syscall_delivery=ref Now and pause_delivery=ref Later
let result=ref 0
let syscall_action=ref(fun (_:thread)->())
let promises:int Lwt.t list ref=ref[]
let dispatch mode label value before=
 match mode with Now->before();Lwt.return value|Failed error->before();Lwt.fail error|Thrown error->before();raise error
 |Parked->fst(Lwt.wait())
 |Later|Later_failed _->let promise,resolver=Lwt.task()in Lwt.on_cancel promise(fun()->emit(label^".cancel")[][]);
  pending:= !pending@[label,(fun()->if Lwt.is_sleeping promise then(begin before();match mode with Later_failed error->Lwt.wakeup_later_exn resolver error|_->Lwt.wakeup_later resolver value end))];promise
let syscall thread number=emit "syscall"[thread.tid;number][];let promise=dispatch !syscall_delivery "syscall" !result(fun()->(!syscall_action)thread)in promises:=promise::!promises;promise
let pause()=emit "pause"[][];dispatch !pause_delivery "pause"()(fun()->())
let promise_state promise=emit "state"[][];Lwt.state promise
let detached:unit Lwt.t list ref=ref[]
let async body=emit "async"[][];Lwt.async(fun()->let promise=body()in detached:=promise::!detached;promise)
let efault=14 and eio=5

(* Frozen policy follows; edits above only name primitive accesses. *)
let dump th =
  let r i = Guest.get th.ctx i in
  Log.err (fun m ->
      m "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" (get_pid th) th.tid
        (r Guest.r_esr) (r Guest.r_far) (r Guest.r_pc) (r Guest.r_sp) (r 30) (r 0) (r 1) (r 2))

let rec run th : unit Lwt.t =
  let rec loop n =
    if not (get_alive th) then Lwt.return_unit
    else if n = 0 then pause () >>= fun () -> run th
    else Guest.with_space (get_gspace th) (fun () -> step n)
  and step n =
    begin
      if has_pending th then deliver_pending th;
      Guest.enter_space th.ctx (get_space th);
      let esr = Guest.get th.ctx Guest.r_esr in
      let ec = (esr lsr 26) land 0x3f in
      if ec = 0x15 then begin
        increment ();
        let nr = Guest.get th.ctx 8 in
        let pc_before = Guest.get th.ctx Guest.r_pc in
        let p = Lwt.catch (fun () -> syscall th nr) (function
          | Guest.Fault -> Lwt.return (-efault)
          | e ->
          Log.err (fun m -> m "[%d] syscall %d raised %s" (get_pid th) nr (Printexc.to_string e));
          Lwt.return (-eio)) in
        let finish r =
          if get_trace () then Log.info (fun m -> m "[%d/%d] sys %d(%#x, %#x, %#x) = %d" (get_pid th) th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2) r);
          (* min_int: no return value (execve replaced the image, or exit) *)
          if r <> min_int && Guest.get th.ctx Guest.r_pc = pc_before then Guest.set th.ctx 0 r
        in
        match promise_state p with
        | Lwt.Return r -> finish r; loop (n - 1)
        | Lwt.Fail e -> Lwt.fail e
        | Lwt.Sleep ->
            if get_trace () then Log.info (fun m -> m "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" (get_pid th) th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2));
            p >>= fun r -> finish r; run th
      end
      else
        let far = Guest.get th.ctx Guest.r_far in
        let populated =
          (ec = 0x20 || ec = 0x21 || ec = 0x24 || ec = 0x25)
          && (far >= Guest.high_base
              || match (get_hvm th) with Some h -> let clo,chi = get_cow h in far >= clo && far < chi | None -> false)
          && (match (get_hvm th) with
             | Some h when not (has_page h (far land lnot 0xfff)) ->
                 (try ignore (hvm_page th.proc far); true with Guest.Fault -> false)
             | _ -> false)
        in
        if populated then loop (n - 1)
        else begin
        let signo, code =
          match ec with
          | 0x00 | 0x0e | 0x18 | 0x19 | 0x1c | 0x1d -> (4, 1) (* SIGILL: undefined, sysreg, SVE, FPAC, SME *)
          | 0x20 | 0x21 | 0x24 | 0x25 -> (11, 1) (* SIGSEGV, SEGV_MAPERR *)
          | 0x22 | 0x26 -> (7, 1) (* SIGBUS, BUS_ADRALN *)
          | 0x2c -> (8, 0) (* SIGFPE *)
          | 0x3c -> (5, 1) (* SIGTRAP *)
          | _ -> (11, 0)
        in
        let addr = if signo = 4 || signo = 5 then Guest.get th.ctx Guest.r_pc else far in
        if get_trace () then Log.info (fun m -> m "[%d/%d] signal %d at pc=%#x addr=%#x" (get_pid th) th.tid signo (Guest.get th.ctx Guest.r_pc) addr);
        if (get_mask th) land (1 lsl (signo - 1)) = 0 && deliver th signo ~code ~addr then loop (n - 1)
        else begin
          dump th;
          if (get_pid th) = get_init_pid () then Guest.console_write (Printf.sprintf "\r\n[kykeon] guest killed by signal %d; see log above\r\n" signo);
          proc_exit th.proc signo;
          Lwt.return_unit
        end
      end
    end
  in
  loop 256

let spawn_thread th = async (fun () -> run th)
