open Lwt.Infix
module P=Kernel_sysio
module A=Kernel_sysio_adapter
module O=Ocaml_kernel_sysio_reference
module V=Vfs
exception Fault of string
let checked=ref 0
let context=Lwt.new_key()
type world={args:int array;process:O.proc;object_:O.obj;node:V.node;snapshot:(string*V.node)array option ref;
 mutable ranges:((int*int)*int)list;events:string list ref;writes:string list ref;
 callbacks:(unit->int*string)list ref;pending:(unit->unit)Queue.t;raw:int Lwt.t option ref;
 mutable remaining:int option;mutable ordinal:int;mutable once:bool;mutable mute:bool;mutable pokes:int}
let message=function Fault s->"fault:"^s|e->Printexc.to_string e
let tag=function O.Reg n->"reg:"^string_of_int n.V.ino|O.Dirh _->"directory"|O.Null->"null"|O.Zero->"zero"|O.Rand->"random"|O.PipeR _->"pipe-r"|O.PipeW _->"pipe-w"|O.Other->"other"
let make ?fault ?(mode=0) ?(mutation=0) ?(fixture=0) call =
 V.next_ino:=10;
 let node=V.new_file "regular" in
 let child=V.new_file "child" and second=V.mk(V.Symlink "target")0o777 in
 let table=Hashtbl.create 16 in Hashtbl.add table "z" child;Hashtbl.add table "a" second;
 let directory=V.mk(V.Dir table)0o755 in
 let snapshot=ref(if fixture mod 9=7 then Some[|"cached",child;"next",second|]else None)in
 let kind=match fixture mod 9 with 0->O.Reg node|1->O.Null|2->O.Zero|3->O.Rand|4|7->O.Dirh(directory,snapshot)|_->O.Other in
 let object_={O.k=kind;fl=0;pos=(if fixture mod 9=7 then 1 else 0);refs=1;opath="original"}in
 let fds=Hashtbl.create 8 in if fixture mod 9<>6 then Hashtbl.add fds 2 {O.obj=object_;cloexec=false};
 let process={O.pid=42;fds}in
 let args=match call with O.Pipe->[|400;0o2004000;0;0;0;0|]
 |O.Vector_io _->[|2;100;3;0;0;0|]|O.Getdents->[|2;800;160;0;0;0|]
 |_->[|2;20;4;2;0;0|]in
 let world={args;process;object_;node=directory;snapshot;ranges=[((0,5),2000);((2,8),3000);((5,5),4000)];
  events=ref[];writes=ref[];callbacks=ref[];pending=Queue.create();raw=ref None;remaining=fault;ordinal=0;once=false;mute=false;pokes=0}in
 let change event =
  if not world.once then
  let begins prefix=String.starts_with ~prefix event in
  let fire=match mutation with
  |1->event="arg:1"|2->event="arg:3"|3->event="peek:20:4"|4->begins"poke:"|5->begins"fold.key:"|6->event="array.length"
  |7->begins"sub:"|8->event="arg:2"|9->event="array.new"|10->begins"read:"|11->begins"dtype:"|12->event="store32:400:0"|13->begins"bytes:"|14->begins"pipe.object:false:"|_->false in
  if fire then begin world.once<-true;match mutation with
  |1->world.args.(1)<-2048
  |2->world.args.(3)<-9
  |3->O.trace:=not !(O.trace);world.process.pid<-77
  |4->world.ranges<-[];world.object_.k<-O.Null;world.object_.pos<-99;
    Option.iter(fun entries->if Array.length entries>1 then entries.(1)<-("changed",child))!(world.snapshot)
  |5->Hashtbl.replace table "late" node;directory.V.kind<-V.File{data=V.Mem{b=Bytes.of_string "changed";size=7}}
  |6->world.object_.pos<-2
  |7->world.process.pid<-91
  |8->world.args.(0)<-3;world.object_.pos<-1
  |9->world.snapshot:=Some[|"other",child|]
  |10->Hashtbl.replace world.process.fds 2 {O.obj={object_ with O.k=O.Other;pos=88};cloexec=true}
  |11->directory.V.kind<-V.File{data=V.Mem{b=Bytes.of_string "changed";size=7}}
  |12->world.args.(0)<-500
  |13->world.args.(2)<-1;world.args.(3)<-17
  |14->Hashtbl.replace world.process.fds 0 {O.obj={object_ with O.k=O.Other};cloexec=false}
  |_->()end in
 let log event=
  if not world.mute then world.events:=(Printf.sprintf "%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!(world.events);
  let ordinal=world.ordinal in world.ordinal<-ordinal+1;
  (match world.remaining with Some 0->raise(Fault event)|Some n->world.remaining<-Some(n-1)|None->());
  ignore ordinal;change event in
 let issue event value =
  log event;
  let promise=match mode with
  |2->raise(Fault "I/O invocation")|3->Lwt.fail(Fault "I/O rejected")
  |1|4|5->let p,w=Lwt.task()in Lwt.on_cancel p(fun()->log("cancel:"^event));
    if mode<>5 then Queue.add(fun()->if Lwt.is_sleeping p then if mode=4 then Lwt.wakeup_exn w(Fault "I/O delayed rejection")else Lwt.wakeup w value)world.pending;p
  |_->Lwt.return value in world.raw:=Some promise;promise in
 let poke address text=log(Printf.sprintf "poke:%d:%S"address text);world.pokes<-world.pokes+1;
  world.writes:=(Printf.sprintf "%d:%S"address text)::!(world.writes)in
 let buffer=String.make 128 'x'in
 let buffer_id b=Buffer.length b in
 let effects:O.operations={
  A.arg=(fun index->let value=world.args.(index)in log("arg:"^string_of_int index);value);
  descriptor=(fun process number->log("fd:"^string_of_int number);Hashtbl.find_opt process.O.fds number);
  object_=(fun fd->fd.O.obj);
  view=(fun object_->match object_.O.k with O.Reg n->P.Object_regular n|O.Dirh(n,s)->P.Object_directory(n,s)|O.Null->P.Object_null|O.Zero->P.Object_zero|O.Rand->P.Object_random|_->P.Object_other);
  position=(fun object_->object_.O.pos);set_position=(fun object_ value->log("position:"^string_of_int value);object_.O.pos<-value);
  peek=(fun address length->log(Printf.sprintf "peek:%d:%d"address length);String.sub buffer(address land 63)length);
  trace=(fun()-> !(O.trace));pid=(fun process->process.O.pid);
  length=(fun text->log("length:"^string_of_int(String.length text));String.length text);
  substring=(fun text offset count->log(Printf.sprintf "sub:%d:%d"offset count);String.sub text offset count);
  log=(fun render->log"log";if fixture mod 2=0 then let pid,text=render()in log(Printf.sprintf "logged:%d:%s"pid text)else world.callbacks:=render::!(world.callbacks));
  read=(fun object_ address length->issue(Printf.sprintf "read:%s:%d:%d"(tag object_.O.k)address length)(min length 3));
  write=(fun object_ text->issue(Printf.sprintf "write:%s:%s"(tag object_.O.k)text)(String.length text));
  pread=(fun node offset address length->issue(Printf.sprintf "pread:%d:%d:%d:%d"node.V.ino offset address length)(min length 2));
  bytes=(fun text->log("bytes:"^text);Bytes.of_string text);
  pwrite=(fun node offset data count->issue(Printf.sprintf "pwrite:%d:%d:%s:%d"node.V.ino offset(Bytes.to_string data)count)count);
  inode=(fun node->node.V.ino);dtype=(fun node->log("dtype:"^string_of_int node.V.ino);V.dtype node);
  shared=(fun inode->log("shared:"^string_of_int inode);fixture mod 2=0);
  mirror={A.mirror_length=(fun text->log("length:"^string_of_int(String.length text));String.length text);
   mirror_ranges=(fun inode->log("ranges:"^string_of_int inode);world.ranges);
   mirror_sub=(fun text offset count->log(Printf.sprintf "sub:%d:%d"offset count);String.sub text offset count);
   mirror_poke=poke};
  snapshot_get=( ! );snapshot_set=(fun snapshot entries->snapshot:=Some entries);
  entries=(fun node->log("entries:"^string_of_int node.V.ino);V.entries node);
  fold=(fun callback table before->log"fold";Hashtbl.fold(fun name node acc->log("fold.key:"^name);callback name node acc)table before);
  sort=(fun entries->log"sort";List.sort compare entries);
  array_new=(fun entries->log"array.new";Array.of_list entries);
  array_length=(fun entries->log"array.length";Array.length entries);
  array_get=(fun entries position->log("array.get:"^string_of_int position);entries.(position));
  slot_new=(fun()->ref None);slot_get=( ! );slot_set=(fun slot buffer->slot:=Some buffer);
  buffer_new=Buffer.create;buffer_add=Buffer.add_string;buffer_contents=Buffer.contents;
  (* Three mapped iovec rows; accessing other guest addresses faults. *)
  read64=(fun address->log("read64:"^string_of_int address);match address with 100->20|108->2|116->21|124->0|132->22|140->2|_->raise(Fault"bad iovec"));
  zero=(fun address length->log(Printf.sprintf "zero:%d:%d"address length));
  store64=(fun address value->log(Printf.sprintf "store64:%d:%d"address value));
  store16=(fun address value->log(Printf.sprintf "store16:%d:%d"address value));
  store32=(fun address value->log(Printf.sprintf "store32:%d:%d"address value));
  char=(fun address value->poke address(String.make 1(Char.chr value)));
  poke;
  pipe_buffer=(fun capacity->log("pipe.buffer:"^string_of_int capacity);Buffer.create capacity);
  pipe_new=(fun pbuf readers writers pgen->{O.pbuf;readers;writers;pgen});
  pipe_object=(fun pipe writer flags->log(Printf.sprintf "pipe.object:%b:%d:%d:%d:%d:%d"writer flags(buffer_id pipe.O.pbuf)pipe.readers pipe.writers pipe.pgen);
   {O.k=(if writer then O.PipeW pipe else O.PipeR pipe);fl=flags;pos=0;refs=1;opath=""});
  install=(fun cloexec process object_->log(Printf.sprintf "install:%b:%s:%d"cloexec(tag object_.O.k)object_.fl);
   let rec free n=if Hashtbl.mem process.O.fds n then free(n+1)else n in let n=free 0 in Hashtbl.replace process.fds n {O.obj=object_;cloexec};n)
 }in world,effects
let source call process=match call with O.Read->P.sys_read process|O.Write->P.sys_write process|O.Vector_io mode->P.sys_vector process mode
 |O.Positional_io mode->P.sys_positional process mode|O.Getdents->P.sys_getdents process|O.Pipe->P.sys_pipe process
let snapshot world result=
 let fds=Hashtbl.fold(fun number fd acc->(number,tag fd.O.obj.k,fd.obj.pos,fd.obj.fl,fd.obj.refs,fd.obj.opath,fd.cloexec)::acc)world.process.O.fds[]|>List.sort compare in
 let cached=Option.map(fun entries->Array.to_list entries|>List.map(fun(name,node)->name,node.V.ino,V.dtype node))!(world.snapshot)in
 result,List.rev !(world.events),List.rev !(world.writes),fds,world.process.pid,world.object_.O.pos,tag world.object_.k,cached
let run ?fault ?mode ?mutation ?fixture ?(args=[]) original call=
 let previous_hook= !Lwt.async_exception_hook and async_errors=ref[]in
 Lwt.async_exception_hook:=(fun error->async_errors:=(message error,Lwt.get context)::!async_errors);
 let world,effects=make ?fault ?mode ?mutation ?fixture call in
 List.iter(fun(index,value)->world.args.(index)<-value)args;O.current:=Some effects;O.trace:=true;
 let result=try `Promise(Lwt.with_value context(Some 700)(fun()->if original then O.run call world.process effects.A.arg else A.perform effects(source call world.process)))with error->`Throw(message error)in
 let state()=match result with `Throw error->"throw:"^error|`Promise promise->match Lwt.state promise with Lwt.Return value->"return:"^string_of_int value|Lwt.Fail error->"fail:"^message error|Lwt.Sleep->"pending"in
 let alias=match result,!(world.raw)with `Promise promise,Some raw->promise==raw|_->false in
 let states=ref[snapshot world(state(),alias)]in
 while not(Queue.is_empty world.pending)do let wake=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)wake with error->world.events:=("wake-error:"^message error)::!(world.events));
  states:=snapshot world(state(),alias)::!states done;
 (match result with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());
 states:=snapshot world(state(),alias)::!states;
 List.iter(fun render->let answer=try let pid,text=Lwt.with_value context(Some 999)render in Printf.sprintf "%d:%s"pid text with error->message error in world.events:=("late-log:"^answer)::!(world.events))!(world.callbacks);
 let result=snapshot world(state(),alias)::List.rev !states,List.rev !async_errors in
 Lwt.async_exception_hook:=previous_hook;result,world.ordinal
let check ?fault ?mode ?mutation ?fixture ?args call=
 let old,amount=run ?fault ?mode ?mutation ?fixture ?args true call and fresh,_=run ?fault ?mode ?mutation ?fixture ?args false call in
 incr checked;if old<>fresh then begin
  Printf.eprintf "sysio differs #%d fault=%s mode=%d mutation=%d fixture=%d\n" !checked(match fault with None->"none"|Some n->string_of_int n)(Option.value mode~default:0)(Option.value mutation~default:0)(Option.value fixture~default:0);
  let show snapshot=let(result,events,_,_,_,_,_,_)=snapshot in Printf.eprintf "%s alias=%b\n"(fst result)(snd result);List.iter(Printf.eprintf "%s\n")events in
  List.iter show(fst old);Printf.eprintf "NEW\n";List.iter show(fst fresh);failwith"kernel syscall I/O mismatch"end;amount
let calls=[O.Read;O.Write;O.Vector_io false;O.Vector_io true;O.Positional_io false;O.Positional_io true;O.Getdents;O.Pipe]
let ()=
 List.iter(fun call->for fixture=0 to 8 do for mutation=0 to 14 do ignore(check ~fixture ~mutation call)done done)calls;
 List.iter(fun call->List.iter(fun fixture->List.iter(fun mode->let amount=check ~fixture ~mode call in
  for fault=0 to amount do ignore(check ~fixture ~mode ~fault call)done)[0;1;2;3;4;5])[0;4;6;7])calls;
 Printf.printf "kernel sysio: %d result/state/promise-identity/ordered primitive/fault/cancellation comparisons passed\n%!" !checked
let mirror_case ?fault ?(mutation=0) ranges position text=
 let execute original=
  let world,effects=make ?fault ~mutation (O.Positional_io false)in world.ranges<-ranges;
  let bytes=Bytes.of_string text in let data=Bytes.unsafe_to_string bytes in
  let changed=ref false in
  let poke address text=effects.A.poke address text;
   if mutation=13 && not !changed then (changed:=true;Bytes.fill bytes 0(Bytes.length bytes)'z')in
  let effects={effects with A.poke;mirror={effects.mirror with A.mirror_poke=poke}}in
  O.current:=Some effects;
  let result=try if original then O.shared_mirror_write 99 position data else A.mirror effects.mirror(P.mirror_start 99 position data);"ok"with error->message error in
  result,List.rev !(world.events),List.rev !(world.writes),Bytes.to_string bytes,world.ordinal in
 let old=execute true and fresh=execute false in incr checked;
 if old<>fresh then failwith "shared mirror scalar/order/alias/fault mismatch";
 let _,_,_,_,amount=old in amount
let ()=
 let ranges=[((0,8),100);((2,5),200);((4,1),300)]in
 List.iter(fun position->List.iter(fun text->List.iter(fun mutation->
  let amount=mirror_case ~mutation ranges position text in for fault=0 to amount do ignore(mirror_case ~fault ~mutation ranges position text)done)[0;4;13])
  ["";"a";"abcdef";"\000\255ab"])[min_int;-2;0;1;4;7;max_int];
 let edges=[min_int;-1;0;1;8;max_int]in
 List.iter(fun offset->List.iter(fun size->ignore(mirror_case [((offset,size),max_int)] max_int "abc"))edges)edges;
 List.iter(fun call->List.iter(fun value->ignore(check ~args:[0,value]call);ignore(check ~args:[1,value]call);ignore(check ~args:[2,value]call);ignore(check ~args:[3,value]call))
  [min_int;-1;0;1;2;31;32;max_int])calls;
 let rng=Random.State.make[|0x510;0x2026|]in
 for _=1 to 3000 do
  let call=List.nth calls(Random.State.int rng(List.length calls))in
  ignore(check ~fixture:(Random.State.int rng 9)~mutation:(Random.State.int rng 15)~mode:(Random.State.int rng 6)
   ~args:[2,List.nth[0;1;2;4;16;128;max_int](Random.State.int rng 7)]call)
 done;
 Printf.printf "kernel sysio: %d comparisons including signed register/mirror edges and unsafe data aliases passed\n%!" !checked
let baseline_effects =
 let _,effects=make O.Write in
 {effects with A.length=String.length;substring=String.sub;pid=(fun process->process.O.pid)}
let[@inline never] retained_log original =
 let world,base=make ~fixture:1 O.Write in
 let marker=Bytes.make(1024*1024)'m'and text=String.make(1024*1024)'x'in
 let marker_weak=Weak.create 1 and text_weak=Weak.create 1 in
 Weak.set marker_weak 0(Some marker);Weak.set text_weak 0(Some text);
 world.args.(2)<-String.length text;
 let effects={base with
  A.arg=(fun index->ignore(Sys.opaque_identity marker);base.arg index);
  read=(fun _ _ _->ignore(Sys.opaque_identity marker);Lwt.return 0);
  peek=(fun _ _->text);write=(fun _ _->Lwt.return 0);
  length=String.length;substring=String.sub;pid=(fun process->process.O.pid)}in
 O.current:=Some effects;O.trace:=true;
 let promise=if original then O.run O.Write world.process effects.arg else A.perform effects(P.sys_write world.process)in
 if Lwt_main.run promise<>0 then assert false;
 O.current:=Some baseline_effects;
 marker_weak,text_weak,world.process,List.rev !(world.callbacks),promise
let ()=
 List.iter(fun original->
  let marker,text,process,callbacks,promise=retained_log original in
  Gc.full_major();Gc.full_major();
  if Weak.check marker 0 then failwith "retained stderr renderer kept unrelated guest/I/O closures";
  if not(Weak.check text 0)then failwith "retained stderr renderer lost original data too early";
  process.O.pid<-900;
  Option.iter(fun text->Bytes.set(Bytes.unsafe_of_string text)0 'Y')(Weak.get text 0);
  List.iter(fun render->let pid,preview=render()in
   if pid<>900 || String.length preview<>400 || preview.[0]<>'Y'then failwith "stderr rendering lost live pid/data laziness")callbacks;
  ignore(Sys.opaque_identity promise)
 )[true;false];
 Printf.printf "kernel sysio: retained stderr callback lifetime/live pid/data comparisons passed\n%!"
let ()=
 (* A valid long iovec with zero lengths must run beyond historical 100k
    bounds; the ordinary fake memory above has only three mapped rows. *)
 List.iter(fun original->
  let world,base=make(O.Vector_io false)in world.mute<-true;world.args.(2)<-150001;
  let reads=ref 0 in
  let effects={base with A.read64=(fun address->incr reads;if(address-100)land 15=8 then 0 else 20)}in
  O.current:=Some effects;
  let promise=if original then O.run(O.Vector_io false)world.process effects.arg else A.perform effects(P.sys_vector world.process false)in
  if Lwt_main.run promise<>0 || !reads<>300002 then failwith "unbounded vector stepping changed"
 )[true;false];
 List.iter(fun original->
  let world,base=make(O.Positional_io false)in world.mute<-true;
  world.ranges<-List.init 150001(fun i->((0,1),i));
  let count=ref 0 and checksum=ref 0 in
  let poke address text=incr count;checksum:= !checksum+address;if text<>"x"then assert false in
  let effects={base with A.poke;mirror={base.mirror with A.mirror_poke=poke}}in O.current:=Some effects;
  if original then O.shared_mirror_write 1 0 "x"else A.mirror effects.mirror(P.mirror_start 1 0 "x");
  if !count<>150001 || !checksum<>11250075000 then failwith "unbounded mirror stepping/order changed"
 )[true;false];
 List.iter(fun original->
  let world,effects=make ~fixture:4 O.Getdents in world.mute<-true;world.args.(2)<-0;
  let table=Hashtbl.create 131072 in
  for i=0 to 99999 do Hashtbl.add table(string_of_int i)world.node done;
  world.node.V.kind<-V.Dir table;O.current:=Some effects;
  let call()=if original then O.run O.Getdents world.process effects.arg else A.perform effects(P.sys_getdents world.process)in
  if Lwt_main.run(call())<> -22 then failwith "large directory zero-capacity result changed";
  let cached=Option.get !(world.snapshot)in
  if Array.length cached<>100002 || fst cached.(0)<>"." || snd cached.(0)!=world.node || snd cached.(1)!=world.node then failwith "large directory snapshot changed";
  Hashtbl.add table"later"world.node;
  if Lwt_main.run(call())<> -22 || Option.get !(world.snapshot)!=cached then failwith "cached directory array identity changed"
 )[true;false];
 let size=1024*1024 in
 List.iter(fun original->
  let world,base=make(O.Positional_io false)in world.mute<-true;world.ranges<-[((0,size),100)];
  let data=String.make size 'x'in let count=ref 0 in
  let poke _ text=incr count;if String.length text<>size then assert false in
  let effects={base with A.poke;mirror={base.mirror with A.mirror_poke=poke}}in O.current:=Some effects;
  Gc.full_major();let before=Gc.allocated_bytes()in
  (if original then O.shared_mirror_write 1 0 data else A.mirror effects.mirror(P.mirror_start 1 0 data));
  let allocated=Gc.allocated_bytes()-.before in
  if !count<>1 || allocated>float_of_int(2*size+65536)then failwith "mirror materialized per-byte data";
  Printf.printf "kernel sysio mirror allocation original=%b bytes=%.0f\n%!"original allocated
 )[true;false];
 Printf.printf "kernel sysio: 150001-step vector/mirror, 100k-entry cached arrays and 1MiB allocation guards passed\n%!"
let ()=
 List.iter(fun original->
  let world,effects=make O.Pipe in O.current:=Some effects;
  let result=Lwt_main.run(if original then O.run O.Pipe world.process effects.arg else A.perform effects(P.sys_pipe world.process))in
  let reader=Hashtbl.find world.process.O.fds 0 and writer=Hashtbl.find world.process.O.fds 1 in
  (match reader.O.obj.k,writer.O.obj.k with O.PipeR left,O.PipeW right when left==right && left.O.readers=1 && left.writers=1 && left.pgen=0->()|_->failwith "pipe endpoints lost shared storage/initial state");
  if result<>0 || not reader.cloexec || not writer.cloexec || reader.obj.fl<>2048 || writer.obj.fl<>2049 then failwith "pipe flags changed";
  let world,effects=make O.Pipe in let calls=ref 0 and stored=ref[]in
  let effects={effects with A.install=(fun _ _ _->incr calls;if !calls=1 then -24 else -12);
   store32=(fun address value->stored:=(address,value)::!stored)}in O.current:=Some effects;
  let result=Lwt_main.run(if original then O.run O.Pipe world.process effects.arg else A.perform effects(P.sys_pipe world.process))in
  if result<>0 || List.rev !stored<>[400,-24;404,-12]then failwith "legacy pipe install-error forwarding changed"
 )[true;false];
 Printf.printf "kernel sysio: shared pipe endpoints/flags and legacy install-error writes matched\n%!"
