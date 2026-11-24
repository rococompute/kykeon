module I = Kernel_io
module R = Ocaml_kernel_io_reference
module Native = Kernel_io
module Frozen = Kernel_io_adapter.Make(R.Guest)
open R
open Lwt.Infix
let source ~write o = match o.k with
  | Reg _ -> I.Io_file | Dirh _ -> I.Io_directory
  | Null -> I.Io_null | Zero -> I.Io_zero | Rand -> I.Io_random
  | Tty t -> I.Io_tty (if write then false else Tty.readable t)
  | PipeR p when not write -> I.Io_pipe_read (Buffer.length p.pbuf,p.writers)
  | PipeW p when write -> I.Io_pipe_write (Buffer.length p.pbuf,p.readers,p.pgen)
  | Sockpair {rx;tx} -> if write then I.Io_pipe_write (Buffer.length tx.pbuf,tx.readers,tx.pgen)
      else I.Io_pipe_read (Buffer.length rx.pbuf,rx.writers)
  | Event e -> I.Io_event(e.cnt,e.sema,e.egen)
  | Timer t -> I.Io_timer(t.ticks,t.next,t.interval)
  | Sock k -> if k.stype=2 then I.Io_datagram(not(Queue.is_empty k.udpq))
      else I.Io_stream(Buffer.length k.rx,k.serr,k.eof,k.flow<>None,k.connecting)
  | _ -> I.Io_bad
let effects o ~write ~retry =
  let buffer () = match o.k with PipeR p | PipeW p -> p.pbuf
    | Sockpair {rx;tx} -> (if write then tx else rx).pbuf | Sock k -> k.rx | _ -> assert false in
  { Native.read_file = (fun a n -> match o.k with Reg node -> Vfs.pread_guest node o.pos a n | _ -> assert false);
    write_file = (fun p s -> match o.k with Reg node -> Vfs.write_bytes node p (Bytes.unsafe_of_string s) 0 (String.length s) | _ -> assert false);
    position=(fun ()->o.pos); file_size=(fun ()->match o.k with Reg n -> Vfs.size n | _ -> assert false);
    shared=(fun ()->match o.k with Reg n -> Hashtbl.mem shared_maps n.ino | _ -> assert false);
    mirror=(fun p s->match o.k with Reg n -> shared_mirror_write n.ino p s | _ -> assert false);
    set=(fun field value -> match field,o.k with
      | I.Io_position,_ -> o.pos<-value
      | I.Io_count,Event e -> e.cnt<-value
      | I.Io_generation,Event e -> e.egen<-value
      | I.Io_generation,PipeW p -> p.pgen<-value
      | I.Io_generation,Sockpair {tx;_} -> tx.pgen<-value
      | I.Io_ticks,Timer t -> t.ticks<-value
      | I.Io_next,Timer t -> t.next<-value
      | I.Io_error,Sock k -> k.serr<-value | _ -> assert false);
    random=Mirage_crypto_rng.generate;
    tty_read=(fun n->match o.k with Tty t -> Tty.read t n | _ -> assert false);
    tty_write=(fun s->match o.k with Tty t -> Tty.write t s | _ -> assert false);
    buffer_sub=(fun p n->Buffer.sub (buffer ()) p n);
    buffer_clear=(fun ()->Buffer.clear (buffer ()));
    buffer_add=(fun s->Buffer.add_string (buffer ()) s);
    take_datagram=(fun ()->match o.k with Sock k -> Option.map (fun (_,_,s)->s) (Queue.take_opt k.udpq) | _ -> assert false);
    send=(fun s->emit "socket.send" s; Lwt.return(String.length s));
    clock=mono_ns; notify;
    wait=(fun deadline->wait_until ~deadline () (fun ()->if I.wait_ready(source ~write o) then Some() else None)
      >|=function `Ok ()->true|_->false);
    retry }
let memory : Native.memory = {memset=Guest.memset;poke=Guest.poke;store64=Guest.set_u64}
let rec read o a n =
  Native.perform memory (effects o ~write:false ~retry:(fun ()->read o a n))
    (I.read_object String.length (source ~write:false o) (o.fl land o_nonblock<>0) a n)
let rec write o s =
  Native.perform memory (effects o ~write:true ~retry:(fun ()->write o s))
    (I.write_object String.length (source ~write:true o) (o.fl land o_nonblock<>0) (o.fl land o_append<>0) s)
let buffer text = let b=Stdlib.Buffer.create(String.length text) in Stdlib.Buffer.add_string b text;b
let pipe text value generation = {pbuf=buffer text;readers=value;writers=value;pgen=generation}
let make tag value queued generation flags =
  let text=String.make queued 'b' in
  let sock () = {stype=1;rx=buffer text;serr=0;eof=false;flow=None;connecting=false;udpq=Queue.create()} in
  let kind=match tag with
    | 0 -> Reg {ino=1;size=value} | 1 -> Dirh () | 2 -> Null | 3 -> Zero | 4 -> Rand
    | 5 -> Tty {ready=false;input=text} | 6 -> Tty {ready=true;input=text}
    | 7 -> PipeR(pipe text value generation) | 8 -> PipeW(pipe text value generation)
    | 9 -> Sockpair {rx=pipe text value generation;tx=pipe text value generation}
    | 10 | 11 -> Event {cnt=value;sema=tag=11;egen=generation}
    | 12 -> Timer {ticks=value;next=generation;interval=value}
    | 13 | 14 -> let s=sock () in let s={s with stype=2} in
        if tag=14 then Queue.add ("ip",12,text) s.udpq; Sock s
    | 15 -> let s=sock () in Sock {s with flow=Some ()}
    | 16 -> let s=sock () in Sock {s with serr=value}
    | 17 -> let s=sock () in Sock {s with eof=true}
    | 18 -> Sock(sock ())
    | 19 -> let s=sock () in Sock {s with connecting=true}
    | 20 -> let s=sock () in Sock {s with flow=Some ();eof=true;serr=value}
    | _ -> Epoll () in
  {k=kind;fl=flags;pos=value}
let wake o =
  let ready_pipe p = Stdlib.Buffer.clear p.pbuf; Stdlib.Buffer.add_string p.pbuf "wake"; p.readers<-1;p.writers<-1 in
  match o.k with
  | Tty t -> t.ready<-true;t.input<-"wake"
  | PipeR p -> ready_pipe p
  | PipeW p -> Stdlib.Buffer.clear p.pbuf;p.readers<-1
  | Sockpair {rx;tx} -> ready_pipe rx;Stdlib.Buffer.clear tx.pbuf;tx.readers<-1
  | Event e -> e.cnt<-9
  | Timer t -> t.ticks<-9;t.next<-0
  | Sock s -> Stdlib.Buffer.add_string s.rx "wake";Queue.add("ip",12,"wake") s.udpq
  | _ -> ()
let snapshot o =
  let pipe p = [p.readers;p.writers;p.pgen], [Stdlib.Buffer.contents p.pbuf] in
  let numbers,texts=match o.k with
    | Reg n->[n.ino;n.size],[] | Tty t->[Bool.to_int t.ready],[t.input]
    | PipeR p | PipeW p -> pipe p
    | Sockpair {rx;tx} -> let a,b=pipe rx and c,d=pipe tx in a@c,b@d
    | Event e->[e.cnt;e.egen],[] | Timer t->[t.ticks;t.next;t.interval],[]
    | Sock s->[s.serr;Bool.to_int s.eof;Bool.to_int s.connecting],
        Stdlib.Buffer.contents s.rx :: List.of_seq(Seq.map (fun (_,_,s)->s) (Queue.to_seq s.udpq))
    | _ -> [],[] in
  o.pos,o.fl,numbers,texts
let capture failure success factory f =
  let o=factory() in
  events:=[];index:=0;R.failure:=failure;wait_success:=success;
  on_read:=(fun ()->o.pos<-o.pos+101);
  after_wait:=(fun ()->wake o);
  let outcome=try Ok(Lwt_main.run(f o)) with Fault->Error "fault"
    | Invalid_argument s->Error("invalid:"^s) | Failure s->Error("failure:"^s) in
  outcome,List.rev !events,snapshot o
let checked=ref 0
let same label expected actual = incr checked;
  if expected<>actual then begin
    Printf.eprintf "Mismatch %s at %d\n" label !checked;
    let dump (outcome,events,(_,_,ns,ss)) =
      Printf.eprintf "%s state=%s texts=%s\n" (match outcome with Ok n->string_of_int n|Error s->s) (ints ns) (String.concat ";" (List.map String.escaped ss));
      List.iter(fun(a,b)->Printf.eprintf "  %s %S\n" a b)events in
    dump expected;dump actual;failwith "object I/O differs"
  end
let check ?failure success factory a n data =
  same "read" (capture failure success factory (fun o->obj_read () o a n))
    (capture failure success factory (fun o->read o a n));
  same "write" (capture failure success factory (fun o->obj_write () o data))
    (capture failure success factory (fun o->write o data))
let () =
  Hashtbl.add shared_maps 1 ();
  let values=[min_int; -1;0;1;8;65536;max_int] in
  List.iter(fun tag->List.iter(fun value->List.iter(fun n->List.iter(fun flags->
    List.iter(fun success->List.iter(fun failure->
      let factory()=make tag value (if value>0 then value mod 17 else 0) value flags in
      result:=value;clock:=20;
      let data=String.init (if n>=0 && n<=64 then n else 8) (fun i->Char.chr ((i*41+17) land 255)) in
      check ?failure success factory max_int n data
    )[None;Some 0;Some 1;Some 2;Some 3;Some 4;Some 5;Some 6;Some 7]) [false;true]
  )[0;o_nonblock;o_append;o_append lor o_nonblock]) [min_int;-1;0;1;7;8;9;64;max_int]) values) (List.init 22 Fun.id);
  List.iter(fun queued->List.iter(fun value->List.iter(fun nonblock->List.iter(fun success->
    check success (fun()->make 8 value queued max_int (if nonblock then o_nonblock else 0)) 64 8 "abcdefgh"
  )[false;true])[false;true]) [0;1]) [65535;65536;65537];
  Hashtbl.clear shared_maps;
  check false (fun()->make 0 9 0 0 o_append) 0 8 "12345678";
  Printf.printf "PASS: %d object I/O result/effect traces and final-state comparisons match original OCaml, including retries, timer firing, buffer faults and post-read position changes.\n" !checked

let () =
 let source = effects (make 2 0 0 0 0) ~write:true ~retry:(fun () -> Lwt.return 4) in
 let frozen = {
  Frozen.read_file=source.read_file;write_file=source.write_file;position=source.position;
  file_size=source.file_size;shared=source.shared;mirror=source.mirror;set=source.set;
  random=source.random;tty_read=source.tty_read;tty_write=source.tty_write;
  buffer_sub=source.buffer_sub;buffer_clear=source.buffer_clear;buffer_add=source.buffer_add;
  take_datagram=source.take_datagram;send=source.send;clock=source.clock;notify=source.notify;
  wait=source.wait;retry=source.retry
 } in
 let pending, _ = Lwt.task () in
 let raw = Bytes.to_string (Bytes.make 520 'n') in
 let send actual = if actual != raw then failwith "I/O changed borrowed send buffer"; pending in
 if Frozen.perform {frozen with send} (I.Io_send raw) != pending ||
    Native.perform memory {source with send} (I.Io_send raw) != pending then
    failwith "I/O wrapped the raw send promise";
 let key = Lwt.new_key () in
 let marker = Failure "I/O actual write failure" in
 let trace perform =
  let owner = Weak.create 1 and contexts = ref [] in
  let observe () =
   Gc.full_major (); Gc.full_major ();
   contexts := (Lwt.get key, Weak.check owner 0) :: !contexts
  in
  let pending, wake = Lwt.task () in
  let write offset bytes =
   if offset <> 48 || (match Weak.get owner 0 with Some original -> original != bytes | None -> true) then failwith "I/O write changed callback inputs";
   observe (); pending
  in
  let[@inline never] start () =
   let data = Bytes.to_string (Bytes.make 8192 'b') in
   Weak.set owner 0 (Some data);
   perform write (I.Io_write_file (48,data,fun result ->
    if result <> 7 then failwith "I/O changed write result";
    observe (); raise marker))
  in
  let result = Lwt.with_value key (Some 17) start in
  observe ();
  Lwt.with_value key (Some 22) (fun () -> Lwt.wakeup wake 7);
  observe ();
  if (match Lwt.state result with Lwt.Fail error -> error != marker | _ -> true) then
    failwith "I/O changed delayed continuation exception identity";
  List.rev !contexts
 in
 let old = trace (fun write_file -> Frozen.perform {frozen with write_file}) in
 let fresh = trace (fun write_file -> Native.perform memory {source with write_file}) in
 if old <> fresh then begin
  let show stages = String.concat "," (List.map (fun (scope,alive) ->
    Printf.sprintf "%s:%b" (Option.fold ~none:"-" ~some:string_of_int scope) alive) stages) in
  Printf.eprintf "I/O write Weak phases frozen=%s source=%s\n" (show old) (show fresh);
  failwith "I/O changed write-buffer or Lwt scope lifetimes"
 end;
 print_endline "PASS: exact frozen write Weak/context/fault phases and raw send promise and buffer identity."
