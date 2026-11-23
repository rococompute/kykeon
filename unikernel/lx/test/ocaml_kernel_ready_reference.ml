(* Frozen readiness bodies from 3da02e3; only Buffer/Tty/clock/fold
   primitives are observed. Native mutable records retain original semantics. *)
module Policy=Kernel_policy
exception Fault
exception Stop
let events=ref[]and ordinal=ref 0 and fault=ref None and stop=ref None
let hook=ref(fun (_:string)->())
let emit name values=events:=(name,values)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fault then raise Fault;if Some n= !stop then raise Stop;(!hook)name
let identities:Obj.t list ref=ref[]
let id value=let value=Obj.repr value in let rec find n=function []->identities:= !identities@[value];n|old::tail->if old==value then n else find(n+1)tail in find 0 !identities
module Buffer=struct include Buffer let length value=emit"buffer"[id value];Buffer.length value end
module Tty=struct type t={id:int;mutable visible:bool;mutable in_gen:int}
 let readable t=emit"terminal"[t.id];t.visible end
module Hashtbl=struct include Hashtbl
 let fold fn table initial=emit"fold"[id table];Hashtbl.fold(fun key value before->emit"visit"[key];fn key value before)table initial
end
type pipe={pbuf:Buffer.t;mutable readers:int;mutable writers:int;mutable pgen:int}
type obj={mutable k:okind}
and okind=Reg of int|Dirh of int*(string*int)array option ref|Tty of Tty.t|PipeR of pipe|PipeW of pipe
 |Sockpair of{rx:pipe;tx:pipe;creator_pid:int}|Event of{mutable cnt:int;sema:bool;mutable egen:int}
 |Epoll of(int,epi)Hashtbl.t|Timer of{mutable next:int;mutable interval:int;mutable ticks:int}|Null|Zero|Rand|Sock of sock
and sock={stype:int;rx:Buffer.t;mutable eof:bool;mutable serr:int;mutable flow:unit option;mutable sgen:int;udpq:unit Queue.t}
and epi={mutable ev:int;eobj:obj;mutable last:int;mutable lastgen:int}
let now=ref 0
let mono_ns()=emit"clock"[!now];!now
(* readiness: (readable, writable, hangup) *)
let rec poll_obj o =
  let state = match o.k with
  | Reg _ | Dirh _ | Null | Zero | Rand -> Policy.Poll_always
  | Tty t -> Policy.Poll_tty (Tty.readable t)
  | PipeR p -> Policy.Poll_pipe_read (Buffer.length p.pbuf, p.writers)
  | PipeW p -> Policy.Poll_pipe_write (Buffer.length p.pbuf, p.readers)
  | Sockpair { rx; tx; _ } -> Policy.Poll_socketpair (Buffer.length rx.pbuf, rx.writers, Buffer.length tx.pbuf)
  | Event e -> Policy.Poll_event e.cnt
  | Timer t ->
      let ticks = t.ticks and deadline = t.next in
      let now = if Policy.timer_needs_clock ticks deadline then mono_ns () else 0 in
      Policy.Poll_timer (ticks, deadline, now)
  | Epoll h -> Policy.Poll_epoll (Hashtbl.fold (fun _ e acc -> acc || epi_events e <> 0) h false)
  | Sock k -> if k.stype = 2 then Policy.Poll_datagram (not (Queue.is_empty k.udpq))
      else Policy.Poll_stream (Buffer.length k.rx, k.eof, k.serr, k.flow <> None)
  in
  let ((readable, writable), hangup) = Policy.poll_state state in
  (readable, writable, hangup)

and ready_mask o ev =
  let r, w, h = poll_obj o in
  Policy.ready_mask r w h ev

(* Each wake source counts its events (a write to an eventfd or pipe, data
   on a socket, a key on the tty).  Linux's EPOLLET reports a new edge on
   every such event even when the fd was already readable; mio's waker writes
   to an eventfd it never drains, and depends on it. *)
and gen_of o =
  match o.k with
  | Event e -> e.egen
  | PipeR p -> p.pgen
  | Sockpair { rx; _ } -> rx.pgen
  | Sock k -> k.sgen
  | Tty t -> t.Tty.in_gen
  | _ -> 0

(* events to report now; for EPOLLET the bits that rose since the last
   report, plus readability again after a new event *)
and epi_events e =
  let current = ready_mask e.eobj e.ev in
  Policy.epoll_events e.ev current e.last (gen_of e.eobj) e.lastgen

