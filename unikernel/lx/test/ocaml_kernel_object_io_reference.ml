(* Frozen object-I/O envelope at14a24af. Only primitive observations are
   instrumented; the exact original policy/checked-delegate expressions follow. *)
open Lwt.Infix
module Io=Kernel_io
module Transport=Kernel_transport
exception Fault of int
exception Harness_failure of string
let context:string Lwt.key=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and failure=ref None
let fault=ref(Fault 0)and hook=ref(fun (_:string)->())
let emit name values=
 events:=(name,List.map(fun s->Bytes.to_string(Bytes.of_string s))values,Lwt.get context)::!events;
 let before= !ordinal in incr ordinal;if Some before= !failure then raise !fault;(!hook)name
let observe name show value=emit name[show value];value
let word name value=observe name string_of_int value
let boolean name value=observe name string_of_bool value
let delivery=ref 0
let queue:(unit->unit)Queue.t=Queue.create()
let raw:unit Lwt.t list ref=ref[]
let async name value=
 emit name[];match !delivery with
 |1->Lwt.fail(Fault 701)|2->raise(Fault 702)
 |3|4|5->let pending,wake=Lwt.task()in raw:=pending::!raw;
   if !delivery<>5 then Queue.add(fun()->if Lwt.is_sleeping pending then
    if !delivery=4 then Lwt.wakeup_exn wake(Fault 703)else Lwt.wakeup wake())queue;
   pending>|=fun()->value
 |_->Lwt.return value
module Buffer=struct
 include Stdlib.Buffer
 let length buffer=word"buffer.length"(length buffer)
 let sub buffer offset count=emit"buffer.sub"[string_of_int offset;string_of_int count];sub buffer offset count
 let clear buffer=emit"buffer.clear"[];clear buffer
 let add_string buffer text=emit"buffer.add"[text];add_string buffer text
end
module String=struct include String let length text=word"string.length"(length text)end
module Queue=struct include Queue
 let is_empty queue=boolean"queue.empty"(is_empty queue)
 let take_opt queue=emit"queue.take"[];take_opt queue
end
module Guest=struct
 let memset address value count=emit"zero"[string_of_int address;string_of_int value;string_of_int count]
 let poke address text=emit"poke"[string_of_int address;text]
 let set_u64 address value=emit"store64"[string_of_int address;string_of_int value]
end
module Io_runtime=struct
 include Kernel_io_adapter.Make(Guest)
 let perform effects program=emit"io.perform"[];perform effects program
end
module Tty=struct
 type t={mutable ready:bool;mutable input:string}
 let readable t=boolean"tty.readable"t.ready
 let read t count=emit"tty.read"[string_of_int count];let count=min count(Stdlib.String.length t.input)in let text=Stdlib.String.sub t.input 0 count in t.input<-Stdlib.String.sub t.input count(Stdlib.String.length t.input-count);text
 let write _ text=emit"tty.write"[text]
end
module Vfs=struct
 type node={ino:int;mutable size:int}
 let size node=word"file.size"node.size
 let pread_guest _ position address count=emit"file.read.args"[string_of_int position;string_of_int address;string_of_int count];async"file.read"3
 let write_bytes _ position buffer offset count=emit"file.write.args"[string_of_int position;Bytes.sub_string buffer offset count];async"file.write"count
end
module Mirage_crypto_rng=struct let generate count=emit"random"[string_of_int count];Stdlib.String.make count 'r'end
type pipe={pbuf:Buffer.t;mutable readers:int;mutable writers:int;mutable pgen:int}
type event={mutable cnt:int;sema:bool;mutable egen:int}
type timer={mutable ticks:int;mutable next:int;mutable interval:int}
type sock={mutable stype:int;rx:Buffer.t;mutable serr:int;mutable eof:bool;mutable flow:int option;mutable connecting:bool;
 udpq:(string*int*string)Queue.t;mutable peer:(string*int)option;mutable lport:int;mutable sgen:int}
type obj={mutable k:okind;mutable fl:int;mutable pos:int}
and okind=Reg of Vfs.node|Dirh of unit|Null|Zero|Rand|Tty of Tty.t|PipeR of pipe|PipeW of pipe
 |Sockpair of{rx:pipe;tx:pipe}|Event of event|Timer of timer|Sock of sock|Epoll of unit
module Net=struct let stack:int option ref=ref(Some 7)end
module Observed=struct
 let kind(o:obj)=emit"object.kind"[];o.k
 let flags(o:obj)=word"object.flags"o.fl
 let position(o:obj)=word"object.position"o.pos
 let pipe_buffer(p:pipe)=emit"pipe.buffer"[];p.pbuf
 let pipe_readers(p:pipe)=word"pipe.readers"p.readers
 let pipe_writers(p:pipe)=word"pipe.writers"p.writers
 let pipe_generation(p:pipe)=word"pipe.generation"p.pgen
 let event_count(e:event)=word"event.count"e.cnt
 let event_semaphore(e:event)=boolean"event.semaphore"e.sema
 let event_generation(e:event)=word"event.generation"e.egen
 let timer_ticks(t:timer)=word"timer.ticks"t.ticks
 let timer_next(t:timer)=word"timer.next"t.next
 let timer_interval(t:timer)=word"timer.interval"t.interval
 let socket_type(s:sock)=word"socket.type"s.stype
 let socket_buffer(s:sock)=emit"socket.buffer"[];s.rx
 let socket_error(s:sock)=word"socket.error"s.serr
 let socket_eof(s:sock)=boolean"socket.eof"s.eof
 let socket_flow(s:sock)=emit"socket.flow"[if s.flow=None then"none"else"some"];s.flow
 let socket_connecting(s:sock)=boolean"socket.connecting"s.connecting
 let socket_queue(s:sock)=emit"socket.queue"[];s.udpq
 let socket_peer(s:sock)=emit"socket.peer"[];s.peer
 let network()=let network= !(Net.stack)in emit"network"[Option.fold~none:"none"~some:string_of_int network];network
end
let o_nonblock=0o4000 and o_append=0o2000
let shared_maps:(int,unit)Hashtbl.t=Hashtbl.create 4
let shared_mirror_write inode position text=emit"mirror"[string_of_int inode;string_of_int position;text]
let notify()=emit"notify"[]
let tty_write=Tty.write
let mono_ns()=word"clock"20
let wait_steps=ref 0
let wait_answer=ref 0
let before_condition=ref(fun()->())
let wait_until ~deadline _ condition=
 emit"wait"[string_of_int deadline];
 let inspect()=(!before_condition)();let ready=condition()in emit"condition"[string_of_bool(Option.is_some ready)];ready in
 if !wait_steps>0 then begin
  decr wait_steps;
  let pending,wake=Lwt.task()in raw:=pending::!raw;
  Queue.add(fun()->if Lwt.is_sleeping pending then Lwt.wakeup wake())queue;
  pending>>=fun()->ignore(inspect());Lwt.return(`Ok())
 end else
 let ready=inspect()in
 if ready=None&& !wait_answer=0 then(let pending,_=Lwt.task()in raw:=pending::!raw;pending>|=fun()->`Timeout)else
 async"wait.reply"(match !wait_answer,ready with 0,Some()->`Ok()|1,_->`Intr|2,_->`Dead|_->`Timeout)
let transport_effects socket network=
 emit"transport.effects"[Option.fold~none:"none"~some:string_of_int network];
 {Kernel_transport_adapter.allowed=(fun ip port->emit"allowed"[ip;string_of_int port];true);
 random_byte=(fun()->word"random.byte"3);port=(fun()->word"socket.port"socket.lport);
 set=(fun field value->emit"transport.set"[string_of_int value];match field with
 |Transport.Transport_port->socket.lport<-value|Transport.Transport_error->socket.serr<-value
 |Transport.Transport_eof->socket.eof<-value<>0|Transport.Transport_generation->socket.sgen<-value);
 listen=(fun port->emit"listen"[string_of_int port]);
 send=(fun port ip remote text->emit"send"[string_of_int port;ip;string_of_int remote;text]);
 queue_write=(fun text complete->emit"queue.write"[text];complete true);
 enqueue=(fun ip port text->emit"enqueue"[ip;string_of_int port;text];Queue.add(ip,port,text)socket.udpq);notify}
module Transport_runtime=struct include Kernel_transport_adapter
 let perform effects plan=emit"transport.perform"[];perform effects plan
end

let io_source ~write o = match (Observed.kind o) with
  | Reg _ -> Io.Io_file
  | Dirh _ -> Io.Io_directory
  | Null -> Io.Io_null | Zero -> Io.Io_zero | Rand -> Io.Io_random
  | Tty t -> Io.Io_tty (if write then false else Tty.readable t)
  | PipeR p when not write -> Io.Io_pipe_read (Buffer.length (Observed.pipe_buffer p), (Observed.pipe_writers p))
  | PipeW p when write -> Io.Io_pipe_write (Buffer.length (Observed.pipe_buffer p), (Observed.pipe_readers p), (Observed.pipe_generation p))
  | Sockpair {rx;tx;_} -> if write then Io.Io_pipe_write (Buffer.length (Observed.pipe_buffer tx), (Observed.pipe_readers tx), (Observed.pipe_generation tx))
      else Io.Io_pipe_read (Buffer.length (Observed.pipe_buffer rx), (Observed.pipe_writers rx))
  | Event e -> Io.Io_event ((Observed.event_count e),(Observed.event_semaphore e),(Observed.event_generation e))
  | Timer t -> Io.Io_timer ((Observed.timer_ticks t),(Observed.timer_next t),(Observed.timer_interval t))
  | Sock k -> if (Observed.socket_type k)=2 then Io.Io_datagram (not (Queue.is_empty (Observed.socket_queue k)))
      else Io.Io_stream (Buffer.length (Observed.socket_buffer k),(Observed.socket_error k),(Observed.socket_eof k),(Observed.socket_flow k)<>None,(Observed.socket_connecting k))
  | _ -> Io.Io_bad

let io_effects th o ~write ~send ~retry =
  let buffer () = match (Observed.kind o) with
    | PipeR p | PipeW p -> (Observed.pipe_buffer p)
    | Sockpair {rx;tx;_} -> (Observed.pipe_buffer (if write then tx else rx))
    | Sock k -> (Observed.socket_buffer k) | _ -> assert false in
  let ()=emit "io.effects" [] in
  { Io_runtime.read_file = (fun address length -> match (Observed.kind o) with
      | Reg n -> Vfs.pread_guest n (Observed.position o) address length | _ -> assert false);
    write_file = (fun position data -> match (Observed.kind o) with
      | Reg n -> Vfs.write_bytes n position (Bytes.unsafe_of_string data) 0 (String.length data) | _ -> assert false);
    position = (fun () -> (Observed.position o));
    file_size = (fun () -> match (Observed.kind o) with Reg n -> Vfs.size n | _ -> assert false);
    shared = (fun () -> match (Observed.kind o) with Reg n -> Hashtbl.mem shared_maps n.ino | _ -> assert false);
    mirror = (fun position data -> match (Observed.kind o) with Reg n -> shared_mirror_write n.ino position data | _ -> assert false);
    set = (fun field value -> emit "io.set" [string_of_int value]; match field, (Observed.kind o) with
      | Io.Io_position, _ -> o.pos <- value
      | Io.Io_count, Event e -> e.cnt <- value
      | Io.Io_generation, Event e -> e.egen <- value
      | Io.Io_generation, PipeW p -> p.pgen <- value
      | Io.Io_generation, Sockpair {tx;_} -> tx.pgen <- value
      | Io.Io_ticks, Timer t -> t.ticks <- value
      | Io.Io_next, Timer t -> t.next <- value
      | Io.Io_error, Sock k -> k.serr <- value
      | _ -> assert false);
    random = (fun length -> Mirage_crypto_rng.generate length);
    tty_read = (fun length -> match (Observed.kind o) with Tty t -> Tty.read t length | _ -> assert false);
    tty_write = (fun data -> match (Observed.kind o) with Tty t -> tty_write t data | _ -> assert false);
    buffer_sub = (fun offset length -> Buffer.sub (buffer ()) offset length);
    buffer_clear = (fun () -> Buffer.clear (buffer ()));
    buffer_add = (fun data -> Buffer.add_string (buffer ()) data);
    take_datagram = (fun () -> match (Observed.kind o) with Sock k -> Option.map (fun (_,_,data) -> data) (Queue.take_opt (Observed.socket_queue k)) | _ -> assert false);
    send; clock = mono_ns; notify;
    wait = (fun deadline -> wait_until ~deadline th (fun () -> if Io.wait_ready (io_source ~write o) then Some () else None)
      >|= function `Ok () -> true | _ -> false);
    retry }


let rec obj_read th o address length : int Lwt.t =
  let source = io_source ~write:false o in
  Io_runtime.perform (io_effects th o ~write:false ~send:(fun _ -> assert false)
    ~retry:(fun () -> obj_read th o address length))
    (Io.read_object String.length source ((Observed.flags o) land o_nonblock <> 0) address length)

let rec obj_write th o data : int Lwt.t =
  let source = io_source ~write:true o in
  Io_runtime.perform (io_effects th o ~write:true
    ~send:(fun data -> match (Observed.kind o) with Sock k -> sock_send th k o data None | _ -> assert false)
    ~retry:(fun () -> obj_write th o data))
    (Io.write_object String.length source ((Observed.flags o) land o_nonblock <> 0) ((Observed.flags o) land o_append <> 0) data)

and sock_send _ k _ data destination =
  let network = (Observed.network ()) in
  let plan = Transport.send_plan (Observed.socket_type k) (Observed.socket_error k) (Observed.socket_connecting k) ((Observed.socket_flow k) <> None) (Observed.socket_eof k)
    (network <> None) (Observed.socket_peer k) destination data (String.length data) in
  Lwt.return (Transport_runtime.perform (transport_effects k network) plan)

