module D=Kernel_descriptor
module A=Kernel_descriptor_adapter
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
  |Null|Zero|Rand->D.Descriptor_character|PipeR p->D.Descriptor_reader p|PipeW p->D.Descriptor_writer p
  |Sockpair{rx;tx;_}->D.Descriptor_pair(rx,tx)|Sock s->D.Descriptor_socket s|_->D.Descriptor_other);
 pipe_get=(fun p->function D.Pipe_readers->p.readers|D.Pipe_writers->p.writers|D.Pipe_generation->p.pgen);
 pipe_set=(fun p field v->match field with D.Pipe_readers->R.set_readers p v|D.Pipe_writers->R.set_writers p v|D.Pipe_generation->R.set_generation p v);
 flow=(fun s->s.flow);clear_flow=R.clear_flow;async_close=R.schedule;notify=R.notify;
 size=(fun o->match o.k with Reg n->R.Vfs.size n|_->assert false);clear_directory=R.clear_directory;
 write16=R.Guest.set_u16;keys=(fun()->R.Hashtbl.fold(fun n _ acc->n::acc)p.fds[])
}
let done_value value=D.Descriptor_done value
let make kind word cloexec=
 let pipe id={R.id;pbuf=Buffer.create 0;readers=word;writers=word lxor 7;pgen=word lxor 13}in
 let rx=pipe 1 and tx=pipe 2 in
 let flow={R.id=4;close=(fun()->R.emit "flow-close" [4])}in
 let sock={R.id=3;flow=(if kind=9 then None else Some flow);wq=word}in
 let k=match kind with 0->R.Reg word|1->R.Dirh(7,ref(Some 81))|2->R.Null|3->R.Other|4->R.PipeR rx
   |5->R.PipeW tx|6->R.Sockpair{rx;tx;creator_pid=1}|7->R.Sockpair{rx;tx=rx;creator_pid=1}|_->R.Sock sock in
 let first={R.id=1;k;fl=word;pos=word lxor 23;refs=word;opath="/one"}in
 let second={R.id=2;k=R.Sock sock;fl=0;pos=0;refs=1;opath="/two"}in
 let source={R.obj=first;cloexec}in
 let p={R.fds=Stdlib.Hashtbl.create 16}in
 List.iter(fun(n,obj,ce)->Stdlib.Hashtbl.replace p.fds n {R.obj;cloexec=ce})[-2,second,false;0,first,cloexec;1,second,true;2,first,false;4,second,false];
 p,source,[first;second],[rx;tx],sock
let snapshot p objs pipes sock=
 let table=Stdlib.Hashtbl.fold(fun n f acc->(n,f.obj.id,f.cloexec)::acc)p.fds[]|>List.sort compare in
 let objects=List.map(fun o->o.id,o.fl,o.pos,o.refs,(match o.k with Dirh(_,s)-> !s|_->None))objs in
 let pipes=List.map(fun(p:R.pipe)->p.id,p.readers,p.writers,p.pgen)pipes in
 table,objects,pipes,Option.map(fun(f:R.flow)->f.id)sock.flow,sock.wq
let capture ?failure kind word cloexec args op original=
 let p,source,objs,pipes,sock=make kind word cloexec in
 R.events:=[];R.index:=0;R.failure:=failure;R.deferred:=[];
 let arg n=R.emit "arg" [n];args.(n)in
 let e=effects p arg in
 let run()=match op with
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
