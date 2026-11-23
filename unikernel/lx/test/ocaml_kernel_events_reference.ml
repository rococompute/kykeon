(* Event/epoll bodies frozen from 884538f. Readiness, time, guest memory and
   table operations are instrumented boundaries, with original field order. *)
module Policy=Kernel_policy
module P=Kernel_process
module Process=P
module E=Kernel_events
exception Fault
exception Foreign of int
let scope=Lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let failure=ref None
let error=ref Fault
let index=ref 0
let hook=ref(fun _->())
let emit name values strings=events:=(name,values,strings,Lwt.get scope)::!events;
 let at= !index in incr index;if Some at= !failure then raise !error;(!hook)name
module Guest=struct
 type ctx={registers:int array}
 let words:(int,int)Hashtbl.t=Hashtbl.create 16
 let memory:(int,string)Hashtbl.t=Hashtbl.create 16
 let get ctx i=emit "register"[i][];ctx.registers.(i)
 let get_u32 address=emit "read32"[address][];Option.value ~default:0(Hashtbl.find_opt words address)
 let get_u64 address=emit "read64"[address][];Option.value ~default:0(Hashtbl.find_opt words address)
 let set_u32 address value=emit "write32"[address;value][];Hashtbl.replace memory address("32:"^string_of_int value)
 let set_u64 address value=emit "write64"[address;value][];Hashtbl.replace memory address("64:"^string_of_int value)
 let memset address byte size=emit "zero"[address;byte;size][];Hashtbl.replace memory address(String.make size(Char.chr byte))
end
type timer={mutable next:int;mutable interval:int;mutable ticks:int}
type event={mutable cnt:int;sema:bool;mutable egen:int}
type obj={oid:int;mutable k:kind;mutable fl:int;mutable pos:int;mutable refs:int;mutable gen:int;mutable readiness:bool*bool*bool}
and kind=Timer of timer|Event of event|Epoll of(int,entry)Hashtbl.t|Other
and entry={mutable ev:int;mutable data:int;eobj:obj;mutable last:int;mutable lastgen:int}
type fd={obj:obj;cloexec:bool}
type proc={mutable process_state:((int,fd)Hashtbl.t,unit,int,int,int,unit)P.process_state}
type thread={proc:proc;ctx:Guest.ctx}
let tables:((int,entry)Hashtbl.t*int)list ref=ref[]
let timers:(timer*int)list ref=ref[]
let entries:(entry*int)list ref=ref[]
let identity registry value=match List.find_opt(fun(v,_)->v==value)!registry with Some(_,id)->id|None->let id=List.length !registry+1 in registry:=(value,id)::!registry;id
let table_id=identity tables and timer_id=identity timers and entry_id=identity entries
let timer_field=function E.Timer_next->0|E.Timer_interval->1|E.Timer_ticks->2
let get_timer t field=emit "timer.get"[timer_id t;timer_field field][];match field with E.Timer_next->t.next|E.Timer_interval->t.interval|E.Timer_ticks->t.ticks
let set_timer t field value=emit "timer.set"[timer_id t;timer_field field;value][];match field with E.Timer_next->t.next<-value|E.Timer_interval->t.interval<-value|E.Timer_ticks->t.ticks<-value
let entry_field=function E.Entry_mask->0|E.Entry_data->1|E.Entry_last->2|E.Entry_generation->3
let get_entry e=function E.Entry_mask->e.ev|E.Entry_data->e.data|E.Entry_last->e.last|E.Entry_generation->e.lastgen
let set_entry e field value=emit "entry.set"[entry_id e;entry_field field;value][];match field with E.Entry_mask->e.ev<-value|E.Entry_data->e.data<-value|E.Entry_last->e.last<-value|E.Entry_generation->e.lastgen<-value
let get_fd p number=emit "descriptor"[p.process_state.P.proc_pid;number][];Hashtbl.find_opt p.process_state.P.proc_fds number
let reg th i=Guest.get th.ctx i
let next_obj=ref 100
let resource=function Timer t->"timer",[timer_id t;t.next;t.interval;t.ticks]|Event e->"event",[e.cnt;Bool.to_int e.sema;e.egen]|Epoll h->"epoll",[table_id h]|Other->"other",[]
let mkobj ?(fl=2)kind=let name,values=resource kind in emit "object.new"(fl::values)[name];let oid= !next_obj in incr next_obj;{oid;k=kind;fl;pos=0;refs=1;gen=0;readiness=(false,false,false)}
let install_fd ?(cloexec=false)p object_=emit "install"[object_.oid;Bool.to_int cloexec][];
 let rec scan n=if Hashtbl.mem p.process_state.P.proc_fds n then scan(n+1)else n in let fd=scan 0 in Hashtbl.replace p.process_state.P.proc_fds fd{obj=object_;cloexec};fd
let timespecs:(int,int option)Hashtbl.t=Hashtbl.create 8
let ts_ns address=emit "timespec"[address][];Option.value ~default:None(Hashtbl.find_opt timespecs address)
let clocks=ref[0]
let mono_ns()=emit "clock"[][];match !clocks with []->0|[value]->value|value::rest->clocks:=rest;value
let notify()=emit "notify"[][]
let ready_mask object_ mask=emit "ready"[object_.oid;mask][];let r,w,h=object_.readiness in Policy.ready_mask r w h mask
let gen_of object_=emit "generation"[object_.oid][];object_.gen
let epi_events e=let current=ready_mask e.eobj e.ev in Policy.epoll_events e.ev current e.last(gen_of e.eobj)e.lastgen
let timer_deadline objs=List.fold_left(fun acc o->match o.k with Timer t->Policy.timer_deadline_step acc(get_timer t E.Timer_next)|_->acc)Policy.signed_max objs
module Hashtbl=struct
 let create capacity=emit "table.new"[capacity][];let table=Stdlib.Hashtbl.create capacity in ignore(table_id table);table
 let iter fn table=emit "table.iter"[table_id table][];Stdlib.Hashtbl.iter fn table
 let mem table number=emit "table.member"[table_id table;number][];Stdlib.Hashtbl.mem table number
 let find_opt table number=emit "table.find"[table_id table;number][];Stdlib.Hashtbl.find_opt table number
 let remove table number=emit "table.remove"[table_id table;number][];Stdlib.Hashtbl.remove table number
 let replace table number entry=emit "table.insert"[table_id table;number;entry_id entry;entry.ev;entry.data;entry.last;entry.lastgen;entry.eobj.oid][];Stdlib.Hashtbl.replace table number entry
end
let u32=Policy.u32
let s32=Policy.s32
let ret=Lwt.return
let o_nonblock=0o4000 and o_cloexec=0o2000000
let einval=22 and eexist=17 and enoent=2 and ebadf=9
module Dispatch=Kernel_syscall

let epoll_collect p h evaddr maxev =
  let n = ref 0 in
  Hashtbl.iter
    (fun _ e ->
      let now = ready_mask e.eobj e.ev in
      let report = epi_events e in
      (* falling bits re-arm the edge *)
      set_entry e E.Entry_last(e.last land now);
      if !n < maxev && report <> 0 then begin
        let a = evaddr + (!n * 16) in
        Guest.set_u32 a report;
        Guest.set_u64 (a + 8) e.data;
        incr n;
        set_entry e E.Entry_last(e.last lor report);
        set_entry e E.Entry_generation(gen_of e.eobj);
        if e.ev land (1 lsl 30) <> 0 then set_entry e E.Entry_mask 0 (* EPOLLONESHOT *)
      end)
    h;
  !n


(* Original syscall branches; only field stores use instrumented setters. *)
let syscall th kind=let p=th.proc in let a i=reg th i in match kind with
  | Dispatch.Sys_eventfd ->
      let fl = a 1 in
      ret (install_fd ~cloexec:(fl land o_cloexec <> 0) p (mkobj ~fl:(fl land o_nonblock) (Event { cnt = a 0; sema = fl land 1 <> 0; egen = 0 })))
  | Dispatch.Sys_timer_create ->
      ret (install_fd ~cloexec:(a 1 land o_cloexec <> 0) p (mkobj ~fl:(a 1 land o_nonblock) (Timer { next = 0; interval = 0; ticks = 0 })))
  | Dispatch.Sys_timer_set -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Timer t; _ }; _ } ->
          let its = a 2 in
          let interval = Option.value ~default:0 (ts_ns its) and value = Option.value ~default:0 (ts_ns (its + 16)) in
          if a 3 <> 0 then Guest.memset (a 3) 0 32;
          set_timer t E.Timer_interval interval;
          set_timer t E.Timer_ticks 0;
          set_timer t E.Timer_next (if value = 0 then 0 else if a 1 land 1 <> 0 then value else mono_ns () + value);
          notify ();
          ret 0
      | _ -> ret (-einval))
  | Dispatch.Sys_timer_get -> Guest.memset (a 1) 0 32; ret 0
  | Dispatch.Sys_epoll_create -> ret (install_fd ~cloexec:(a 0 land o_cloexec <> 0) p (mkobj (Epoll (Hashtbl.create 8))))
  | Dispatch.Sys_epoll_ctl -> (
      match (get_fd p (a 0), get_fd p (a 2)) with
      | Some { obj = { k = Epoll h; _ }; _ }, Some target -> (
          let fd = a 2 and ev = a 3 in
          match a 1 with
          | 1 -> if Hashtbl.mem h fd then ret (-eexist) else (Hashtbl.replace h fd { ev = u32 (Guest.get_u32 ev); data = Guest.get_u64 (ev + 8); eobj = target.obj; last = 0; lastgen = gen_of target.obj }; notify (); ret 0)
          | 2 -> Hashtbl.remove h fd; ret 0
          | 3 -> (match Hashtbl.find_opt h fd with Some e -> set_entry e E.Entry_mask(u32(Guest.get_u32 ev)); set_entry e E.Entry_data(Guest.get_u64(ev+8)); set_entry e E.Entry_last 0; set_entry e E.Entry_generation(gen_of e.eobj-1); notify (); ret 0 | None -> ret (-enoent))
          | _ -> ret (-einval))
      | Some { obj = { k = Epoll h; _ }; _ }, None -> if a 1 = 2 then (Hashtbl.remove h (a 2); ret 0) else ret (-ebadf)
      | _ -> ret (-ebadf))
 |_->failwith"unsupported event control syscall"
