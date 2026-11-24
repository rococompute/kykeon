module D=Kernel_descriptor
module A=Kernel_descriptor
module R=Ocaml_kernel_descriptor_reference
open R
let effects p arg={
 A.arg;lookup=(fun n->R.Hashtbl.find_opt p.fds n);required=(fun n->R.Hashtbl.find p.fds n);
 member=(fun n->R.Hashtbl.mem p.fds n);insert=(fun n obj cloexec->R.Hashtbl.replace p.fds n {obj;cloexec});
 remove=(fun n->R.Hashtbl.remove p.fds n);object_of=(fun f->f.obj);
 get_cloexec=(fun f->f.cloexec);set_cloexec=R.set_cloexec;
 get=(fun o->function D.Object_refs->o.refs|D.Object_flags->o.fl|D.Object_position->o.pos);
 set=(fun o field v->match field with D.Object_refs->R.set_refs o v|D.Object_flags->R.set_flags o v|D.Object_position->R.set_position o v);
 kind=(fun o->match o.k with Reg _->D.Descriptor_regular|Dirh _->D.Descriptor_directory
  |Tty _->D.Descriptor_terminal|Null|Zero|Rand->D.Descriptor_character|PipeR p->D.Descriptor_reader p|PipeW p->D.Descriptor_writer p
  |Sockpair{rx;tx;_}->D.Descriptor_pair(rx,tx)|Sock s->D.Descriptor_socket s|_->D.Descriptor_other);
 pipe_get=(fun p->function D.Pipe_readers->p.readers|D.Pipe_writers->p.writers|D.Pipe_generation->p.pgen);
 pipe_set=(fun p field v->match field with D.Pipe_readers->R.set_readers p v|D.Pipe_writers->R.set_writers p v|D.Pipe_generation->R.set_generation p v);
 flow=(fun s->s.flow);clear_flow=R.clear_flow;async_close=R.schedule;notify=R.notify;
 size=(fun o->match o.k with Reg n->R.Vfs.size n|_->assert false);clear_directory=R.clear_directory;
 write16=R.Guest.set_u16;read32=R.Guest.get_u32;write32=R.Guest.set_u32;
 termios_out=(fun o a n->match o.k with Tty t->R.Guest.poke_sub a t.termios 0 n|_->assert false);
 termios_in=(fun o a n->match o.k with Tty t->R.termios_copy t(R.Guest.peek a n)|_->assert false);
 terminal_get=(fun o field->match o.k with Tty t->(match field with D.Terminal_rows->t.ws_rows|D.Terminal_columns->t.ws_cols|D.Terminal_group->t.pgrp)|_->assert false);
 terminal_group=(fun o v->match o.k with Tty t->R.set_group t v|_->assert false);
 terminal_resize=(fun o r c->match o.k with Tty t->R.Tty.resize t r c|_->assert false);
 buffer_length=(fun o->match o.k with Tty t->Buffer.length t.input|PipeR p->Buffer.length p.pbuf|Sock s->Buffer.length s.rx|_->assert false);
 keys=(fun()->R.Hashtbl.fold(fun n _ acc->n::acc)p.fds[])
}
let done_value value=D.Descriptor_done value
let make kind word cloexec=
 let buffer text=let b=Buffer.create 16 in Buffer.add_string b text;b in
 let pipe id={R.id;pbuf=buffer "pipe";readers=word;writers=word lxor 7;pgen=word lxor 13}in
 let rx=pipe 1 and tx=pipe 2 in
 let flow={R.id=4;close=(fun()->R.emit "flow-close" [4])}in
 let sock={R.rx=buffer "network";id=3;flow=(if kind=9 then None else Some flow);wq=word}in
 let k=match kind with 0->R.Reg word|1->R.Dirh(7,ref(Some 81))|2->R.Null|3->R.Other|4->R.PipeR rx
   |5->R.PipeW tx|6->R.Sockpair{rx;tx;creator_pid=1}|7->R.Sockpair{rx;tx=rx;creator_pid=1}|10->R.Tty{termios=Bytes.init 36(fun i->Char.chr((word+i)land 255));ws_rows=word;ws_cols=word lxor 57;pgrp=word lxor 13;input=buffer "terminal"}|_->R.Sock sock in
 let first={R.id=1;k;fl=word;pos=word lxor 23;refs=word;opath="/one"}in
 let second={R.id=2;k=R.Sock sock;fl=0;pos=0;refs=1;opath="/two"}in
 let source={R.obj=first;cloexec}in
 let p={R.fds=Stdlib.Hashtbl.create 16}in
 List.iter(fun(n,obj,ce)->Stdlib.Hashtbl.replace p.fds n {R.obj;cloexec=ce})[-2,second,false;0,first,cloexec;1,second,true;2,first,false;4,second,false];
 p,source,[first;second],[rx;tx],sock
let snapshot p objs pipes sock=
 let table=Stdlib.Hashtbl.fold(fun n f acc->(n,f.obj.id,f.cloexec)::acc)p.fds[]|>List.sort compare in
 let objects=List.map(fun o->o.id,o.fl,o.pos,o.refs,(match o.k with Dirh(_,s)-> !s|_->None),(match o.k with Tty t->Some(Bytes.to_string t.termios,t.ws_rows,t.ws_cols,t.pgrp)|_->None))objs in
 let pipes=List.map(fun(p:R.pipe)->p.id,p.readers,p.writers,p.pgen)pipes in
 table,objects,pipes,Option.map(fun(f:R.flow)->f.id)sock.flow,sock.wq
let capture ?failure kind word cloexec args op original=
 let p,source,objs,pipes,sock=make kind word cloexec in
 R.events:=[];R.index:=0;R.failure:=failure;R.deferred:=[];
 let arg n=R.emit "arg" [n];args.(n)in
 let e=effects p arg in
 let run()=match op with
 |`ioctl->if original then R.ioctl p arg else A.perform e (D.ioctl ())
 |`open_object->if original then(R.obj_open source.obj;0)else A.perform e(D.open_object source.obj(D.Descriptor_done 0))
 |`close_object->if original then(R.obj_close source.obj;0)else A.perform e(D.close_object source.obj(D.Descriptor_done 0))
 |`close->if original then R.close_fd p args.(0)else A.perform e(D.close args.(0)done_value)
 |`allocate->if original then R.alloc_fd ~min:args.(2)p else A.perform e(D.Descriptor_scan(args.(2),done_value))
 |`install->if original then R.install_fd ~cloexec ~min:args.(2)p source.obj else A.perform e(D.install args.(2)source.obj cloexec done_value)
 |`filter->if original then Option.is_some(R.filter_entry source)|>Bool.to_int else A.perform e(D.filter_entry source)|>Option.is_some|>Bool.to_int
 |`copy->if original then(R.copy_entry p args.(2)source;0)else(A.perform e(D.copy_entry args.(2)source);0)
 |(`dup|`dup3|`fcntl|`seek|`close_range as syscall)->if original then R.syscall p arg syscall else
    A.perform e(match syscall with `dup->D.duplicate|`dup3->D.duplicate_to|`fcntl->D.control R.pipe_cap|`seek->D.seek|`close_range->D.close_range)
 in
 let result=try Ok(run())with R.Fault->Error "fault"|Not_found->Error "not-found"in
 let queued=List.rev_map fst !(R.deferred)in
 (* Observe deferred close results independently after the synchronous prefix. *)
 R.failure:=None;List.iter(fun(_,f)->f())(List.rev !(R.deferred));
 result,List.rev !(R.events),snapshot p objs pipes sock,queued
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then begin
 Printf.eprintf "Descriptor mismatch %s #%d\n"label !checked;
 let dump(result,events,_,_)=Printf.eprintf "result=%s\n"(match result with Ok n->string_of_int n|Error m->m);
  List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map string_of_int vs)))events in
 dump expected;dump actual;failwith "descriptor policy differs"end
let check ?failure kind word cloexec args op=
 let label=Printf.sprintf "kind=%d word=%d args=%s"kind word(String.concat ","(Array.to_list(Array.map string_of_int args)))in
 same label(capture ?failure kind word cloexec args op true)(capture ?failure kind word cloexec args op false)
let ()=
 let words=[min_int;min_int+1;-1;0;1;2;1024;2048;3072;524288;max_int]in
 let operations=[`open_object;`close_object;`close;`allocate;`install;`filter;`copy;`dup;`dup3;`fcntl;`seek;`close_range]in
 List.iter(fun kind->List.iter(fun word->List.iter(fun ce->List.iter(fun op->
  List.iter(fun args->check kind word ce args op;for failure=0 to 15 do check ~failure kind word ce args op done)
   [[|0;0;0|];[|0;1;0|];[|0;2;-2|];[|-2;0;max_int|];[|77;1030;min_int|];[|0;1;524288|]]
 )operations)[false;true])words)(List.init 10 Fun.id);
 List.iter(fun kind->List.iter(fun command->List.iter(fun value->
  check kind 1 false [|0;command;value|]`fcntl;
  for failure=0 to 12 do check ~failure kind 1 true [|0;command;value|]`fcntl done
 )words)[0;1;2;3;4;5;6;7;36;37;38;1030;1031;1032;99;min_int;max_int])(List.init 10 Fun.id);
 let rng=Random.State.make[|0x44455343;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do
  let args=[|(if Random.State.bool rng then 0 else word());word();word()|]in
  let kind=Random.State.int rng 10 and value=word()and ce=Random.State.bool rng in
  List.iter(fun op->check kind value ce args op)operations
 done;
 Printf.printf "PASS: %d descriptor allocation/lifetime/duplication/control/seek/range comparisons match original OCaml, including argument order, aliasing, deferred closes and injected-fault prefixes.\n" !checked

let ()=
 let before= !checked in
 let requests=[0x5401;0x5402;0x5403;0x5404;0x802c542a;0x402c542b;0x402c542c;0x402c542d;
  0x5413;0x5414;0x540f;0x5410;0x5429;0x541b;0x540e;0x5422;0x540b;0x5409;0x5421;0x5430;0x5451;0x5450;0;min_int;max_int]in
 List.iter(fun kind->List.iter(fun request->List.iter(fun word->
  let args=[|0;request;word|]in
  check kind word true args `ioctl;
  for failure=0 to 11 do check ~failure kind word false args `ioctl done;
  check kind word true [|77;request;word|]`ioctl;
  check kind word false [|0;request lor(-1 lsl 32);word|]`ioctl
 )[min_int;max_int;-1;0;1;393216;0xffff0000])(List.rev requests))(List.init 11 Fun.id);
 for request=0 to 65535 do
   check 10 1 false [|0;request;0|]`ioctl;
   check 0 1 true [|0;request;0|]`ioctl
 done;
 Printf.printf "PASS: %d ioctl result/state/ordered-primitive comparisons match original OCaml, including all low-16-bit requests, signed aliases, terminal structures, repeated resize reads and injected faults.\n"(!checked-before)

let frozen_effects (e : (_, _, _, _, _) D.effects) = {
  Kernel_descriptor_adapter.arg = e.arg;
  lookup = e.lookup;
  required = e.required;
  member = e.member;
  insert = e.insert;
  remove = e.remove;
  object_of = e.object_of;
  get_cloexec = e.get_cloexec;
  set_cloexec = e.set_cloexec;
  get = e.get;
  set = e.set;
  kind = e.kind;
  pipe_get = e.pipe_get;
  pipe_set = e.pipe_set;
  flow = e.flow;
  clear_flow = e.clear_flow;
  async_close = e.async_close;
  notify = e.notify;
  size = e.size;
  clear_directory = e.clear_directory;
  write16 = e.write16;
  read32 = e.read32;
  write32 = e.write32;
  termios_out = e.termios_out;
  termios_in = e.termios_in;
  terminal_get = e.terminal_get;
  terminal_group = e.terminal_group;
  terminal_resize = e.terminal_resize;
  buffer_length = e.buffer_length;
  keys = e.keys
}

let[@inline never] provider_trace frozen fault =
  let process, source, _, _, _ = make 0 0 false in
  let borrow = Bytes.to_string (Bytes.make 8192 'f') in
  let weak = Weak.create 1 in
  Weak.set weak 0 (Some borrow);
  let live () =
    Gc.full_major ();
    Gc.full_major ();
    Weak.check weak 0
  in
  let events = ref [] and reason = Failure "descriptor read" in
  let observed label = events := (label, live ()) :: !events in
  let effects = effects process (fun _ -> observed "next-provider"; 17) in
  let effects = { effects with get = (fun object_ _ ->
    observed "read-provider";
    if fault then raise reason;
    ignore (Sys.opaque_identity object_);
    43)
  } in
  let action = D.Descriptor_get ({ source.obj with opath = borrow }, D.Object_flags,
    fun value ->
      observed "read-continuation";
      D.Descriptor_arg (0, fun next -> D.Descriptor_done (next, value)))
  in
  let outcome =
    try
      let pair = if frozen then
        Kernel_descriptor_adapter.perform (frozen_effects effects) action
      else
        D.perform effects action
      in
      Ok pair
    with thrown when thrown == reason -> Error ()
  in
  List.rev !events, outcome

let () =
  List.iter (fun fault ->
    let expected = provider_trace true fault in
    let actual = provider_trace false fault in
    if expected <> actual then begin
      let print name (events, _) =
        List.iter (fun (phase, alive) -> Printf.eprintf "%s %s %b\n" name phase alive) events
      in
      print "frozen" expected;
      print "Source" actual;
      failwith "descriptor provider Weak trace differs"
    end
  ) [false; true];
  print_endline "PASS: exact frozen descriptor provider/continuation Weak traces and exception identity matched."
