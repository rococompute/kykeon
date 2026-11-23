(* Frozen wait_until and Sys_futex bodies from 2803c9f. Only native
   primitives are wrapped; all callback/catch/map/bind bodies remain intact. *)
exception Fault
module Policy=Kernel_policy
module Raw_lwt=Lwt
module Raw_hashtbl=Hashtbl
let events=ref[]and count=ref 0 and fault=ref None and fault_kind=ref 0
let context=Raw_lwt.new_key()
let emit name=events:=(Printf.sprintf "%d:%s"(Option.value ~default:(-1)(Raw_lwt.get context))name)::!events;
 let n= !count in incr count;if Some n= !fault then match !fault_kind with
 |0->failwith "wait injected"|1->invalid_arg "wait injected"|_->raise Fault
let identities:Obj.t list ref=ref[]
let id value=let value=Obj.repr value in
 let rec find n=function []->identities:= !identities@[value];n|found::rest->if found==value then n else find(n+1)rest in find 0 !identities
let observe_wait:(unit Raw_lwt.t->unit Raw_lwt.u->unit)ref=ref(fun _ _->())
let observe_map:((unit->string)->unit)ref=ref(fun _->())
module Lwt=struct
 include Raw_lwt
 let wait()=let promise,resolver=Raw_lwt.wait()in emit("new_wait:"^string_of_int(id promise));(!observe_wait)promise resolver;promise,resolver
 let map fn promise=emit("map:"^string_of_int(id promise));let mapped=Raw_lwt.map fn promise in
  (!observe_map)(fun()->match Raw_lwt.state mapped with Raw_lwt.Return _->"return"|Raw_lwt.Fail e->"fail:"^Printexc.to_string e|Raw_lwt.Sleep->"sleep");mapped
 let pick promises=emit("pick:"^String.concat ","(List.map(fun p->string_of_int(id p))promises));Raw_lwt.pick promises
 module Infix=struct let(>>=)=Raw_lwt.bind let(>|=)promise fn=map fn promise end
end
open Lwt.Infix
type thread={id:int;mutable alive:bool;mutable sigmask:int;mutable pending:int list;mutable interrupt:(unit->unit)option}
let futexes:(int,(thread*unit Lwt.u)list)Raw_hashtbl.t=Raw_hashtbl.create 8
let now=ref 0 and real=ref 0. and duration=ref None and memory=ref 0 and translation=ref 0
let changed:unit Lwt.t ref=ref Raw_lwt.return_unit
let sleep: (int->unit Lwt.t)ref=ref(fun _->Raw_lwt.return_unit)
let on_translate=ref(fun()->())and on_store=ref(fun()->())and on_lookup=ref(fun()->())
let mono_ns()=emit("clock:"^string_of_int !now);!now
let real_s()=emit"real";!real
let sleep_ns duration=emit("sleep:"^string_of_int duration);(!sleep)duration
let ts_ns address=emit("timespec:"^string_of_int address);!duration
let deliverable thread=emit("signals:"^string_of_int thread.id);Policy.signals_deliverable thread.sigmask thread.pending
module Guest=struct
 let get_u32 address=emit("read32:"^string_of_int address);!memory
 let tr address=emit("translate:"^string_of_int address);(!on_translate)();address+ !translation
end
module Hashtbl=struct
 let find_opt table address=emit("lookup:"^string_of_int address);(!on_lookup)();Raw_hashtbl.find_opt table address
 let replace table address values=emit("store:"^string_of_int address^":"^string_of_int(List.length values));Raw_hashtbl.replace table address values;(!on_store)()
 let remove table address=emit("remove:"^string_of_int address);Raw_hashtbl.remove table address
end
module Lwt_condition=struct let wait _=emit"changed";!changed end
let ret=Lwt.return
let eagain=11 and eintr=4 and etimedout=110 and enosys=38
let u32=Policy.u32
let futex_wake address limit=
 emit(Printf.sprintf"wake:%d:%d"address limit);
 match Raw_hashtbl.find_opt futexes address with None->0|Some values->
  let rec split n wake rest=if n=0 then List.rev wake,rest else match rest with []->List.rev wake,[]|value::tail->split(n-1)(value::wake)tail in
  let wake,rest=split(max 0 limit)[](List.rev values)in
  if rest=[]then Raw_hashtbl.remove futexes address else Raw_hashtbl.replace futexes address(List.rev rest);
  List.iter(fun(_,resolver)->Raw_lwt.wakeup_later resolver())wake;
  List.length wake

let rec wait_until ?(deadline = max_int) th cond =
  let rec perform = function
    | Policy.Wait_dead -> Lwt.return `Dead
    | Policy.Wait_result value -> Lwt.return (`Ok value)
    | Policy.Wait_interrupted -> Lwt.return `Intr
    | Policy.Wait_timeout -> Lwt.return `Timeout
    | Policy.Wait_condition continue -> perform (continue (cond ()))
    | Policy.Wait_signals continue -> perform (continue (deliverable th))
    | Policy.Wait_clock continue -> perform (continue (mono_ns ()))
    | Policy.Wait_pause delay ->
        let changed_wait = Lwt_condition.wait changed in
        let wake = match delay with None -> changed_wait | Some ns -> Lwt.pick [changed_wait; sleep_ns ns] in
        wake >>= fun () -> wait_until ~deadline th cond
  in
  perform (Policy.wait_step th.alive deadline)


let futex th a =
(
      let uaddr = a 0 and op = a 1 land 0x7f and v = u32 (a 2) in
      match op with
      | 0 | 9 (* WAIT, WAIT_BITSET *) -> (
          if Guest.get_u32 uaddr <> v then ret (-eagain)
          else
            let deadline =
              match ts_ns (a 3) with
              | None -> max_int
              | Some t -> if op = 9 then (if a 1 land 256 <> 0 then mono_ns () + (t - int_of_float (real_s () *. 1e9)) else t) else mono_ns () + t
            in
            let w, u = Lwt.wait () in
            let uaddr = Guest.tr uaddr (* key futexes by physical address *) in
            Hashtbl.replace futexes uaddr ((th, u) :: Option.value ~default:[] (Hashtbl.find_opt futexes uaddr));
            let intr, intr_u = Lwt.wait () in
            (* several signals can arrive before this wait resumes (two
               children exiting): wake it once *)
            th.interrupt <- Some (fun () -> if Lwt.is_sleeping intr then Lwt.wakeup_later intr_u ());
            let waits = [ (w >|= fun () -> 0); (intr >|= fun () -> -eintr) ] in
            let waits = if deadline = max_int then waits else (sleep_ns (deadline - mono_ns ()) >|= fun () -> -etimedout) :: waits in
            let timed = if deliverable th then Lwt.return (-eintr) else Lwt.pick waits in
            timed >|= fun r ->
            th.interrupt <- None;
            (if r <> 0 then match Hashtbl.find_opt futexes uaddr with
              | Some ws -> let ws = List.filter (fun (t, _) -> t != th) ws in if ws = [] then Hashtbl.remove futexes uaddr else Hashtbl.replace futexes uaddr ws
              | None -> ());
            r)
      | 1 | 10 (* WAKE, WAKE_BITSET *) -> ret (futex_wake uaddr v)
      | 3 | 4 (* REQUEUE / CMP_REQUEUE: wake them all; spurious wakeups are allowed *) -> ret (futex_wake uaddr max_int)
      | 5 (* WAKE_OP *) -> ret (futex_wake uaddr v + futex_wake (a 4) (a 3))
      | _ -> ret (-enosys))
