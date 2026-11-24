open Lwt.Infix
module P=Shell_chmod
module A=Shell_chmod_adapter
module O=Ocaml_shell_chmod_reference
module V=Vfs
exception Fault of string
let scope=Lwt.new_key()
let checked=ref 0
let message=function Fault s->"fault:"^s|V.Err n->"vfs:"^string_of_int n|e->Printexc.to_string e
let native_modes={
 A.integer=int_of_string_opt;split=String.split_on_char;length=String.length;get=String.get;drop=Cmd.drop;
 read=(fun(n:V.node)->n.mode);put=(fun(n:V.node)value->n.mode<-value);
 directory=(fun(n:V.node)->match n.kind with V.Dir _->true|_->false);fold=String.fold_left;
}
let native ~resolve ~stderr={A.modes=native_modes;options=(fun args->ignore(Shell_output.opt_flags args));
 resolve;stderr;is_vfs_error=(function V.Err _->true|_->false);
 dummy=(fun()->V.mk(V.File{data=V.Mem{b=Bytes.empty;size=0}})0);
 view=(fun(n:V.node)->match n.kind with V.Dir table->Some table|_->None);iter=Hashtbl.iter}
let checked_modes (e : 'node A.mode_effects) : 'node P.mode_effects = {
 P.integer=e.integer;split=e.split;length=e.length;get=e.get;drop_text=e.drop;
 read=e.read;put=e.put;directory=e.directory;fold=e.fold;
}
let checked_effects (e : ('node,'table) A.effects) : ('node,'table) P.effects = {
 P.modes=checked_modes e.modes;options=e.options;resolve=e.resolve;is_vfs_error=e.is_vfs_error;
 dummy=e.dummy;view=e.view;iter=e.iter;stderr=e.stderr;
}
let run ?fault ?(vfs=false) ?(mutation=0) ?(mode=0) original public input=
 V.next_ino:=10;
 let a=V.new_file"a"and b=V.new_file"b"and c=V.mk(V.Symlink"target")0o777 in
 a.V.mode<-0o600;b.mode<-0o100;
 let table=Hashtbl.create 1 and other=Hashtbl.create 1 in Hashtbl.add table"a"a;Hashtbl.add table"b"b;Hashtbl.add other"c"c;
 let root=V.mk(V.Dir table)0o755 and nested=V.mk(V.Dir other)0o700 in Hashtbl.add table"nested"nested;
 let args=List.map(fun s->Bytes.to_string(Bytes.of_string s))input in
 let events=ref[]and ordinal=ref 0 and outputs=ref[]and pending=Queue.create()and once=ref false and dummy_nodes=ref[]and raw=ref None in
 let event name=
  let i= !ordinal in incr ordinal;events:=Printf.sprintf"%d:%s@%s"i name(match Lwt.get scope with Some n->string_of_int n|None->"none")::!events;
  if fault=Some i then(if vfs then raise(V.Err 2)else raise(Fault name))in
 let mutate name=
  if not !once then begin
   if mutation=1&&name="options"then(once:=true;List.iter(fun s->if String.length s>0 then Bytes.fill(Bytes.unsafe_of_string s)0(String.length s)'X')args);
   if mutation=2&&name="get"then(once:=true;List.iter(fun s->if String.length s>0 then Bytes.set(Bytes.unsafe_of_string s)0 'a')args);
   if mutation=3&&name="fold"then(once:=true;a.V.kind<-V.Dir(Hashtbl.create 1);root.kind<-V.File{data=V.Mem{b=Bytes.empty;size=0}});
   if mutation=4&&name="byte"then(once:=true;a.V.mode<-0o111;b.mode<-0;Hashtbl.replace table"later"c);
   if mutation=5&&name="iter-byte"then(once:=true;Hashtbl.remove table"a";Hashtbl.replace table"later"c;Hashtbl.replace other"new"a);
   if mutation=6&&name="stderr"then(once:=true;List.iter(fun s->if String.length s>=3 then Bytes.blit_string"777"0(Bytes.unsafe_of_string s)0 3)args)
  end in
 let observe name f=event name;let value=f()in mutate name;value in
 let e=native ~resolve:(fun path->observe("resolve:"^path)(fun()->match path with"root"->root|"a"->a|"b"->b|"link"->c|"bad"->raise(V.Err 2)|"throw"->raise(Fault"resolve")|_->a))
  ~stderr:(fun text->event"stderr";outputs:=text::!outputs;mutate"stderr";
   let p=match mode with 1->raise(Fault"stderr-invocation")|2->Lwt.fail(Fault"stderr-reject")|3|4|5->let p,w=Lwt.task()in if mode<>5 then Queue.add(fun()->if mode=3 then Lwt.wakeup w()else Lwt.wakeup_exn w(Fault"later-stderr"))pending;p|_->Lwt.return_unit in raw:=Some p;p)in
 let modes={native_modes with
  A.integer=(fun s->observe("integer:"^s)(fun()->int_of_string_opt s));
  split=(fun sep s->observe("split:"^s)(fun()->String.split_on_char sep s));
  length=(fun s->observe"length"(fun()->String.length s));get=(fun s i->observe"get"(fun()->String.get s i));
  drop=(fun i s->observe"drop"(fun()->Cmd.drop i s));
  fold=(fun callback initial s->observe"fold"(fun()->String.fold_left(fun a c->event"byte";mutate"byte";callback a c)initial s))}in
 let e={e with A.modes;
  options=(fun args->observe"options"(fun()->ignore(Shell_output.opt_flags args)));
  dummy=(fun()->observe"dummy"(fun()->let n=V.mk(V.File{data=V.Mem{b=Bytes.empty;size=0}})0 in dummy_nodes:=n::!dummy_nodes;n));
  iter=(fun callback h->observe"iter"(fun()->Hashtbl.iter(fun k v->event("iter-byte:"^k);mutate"iter-byte";callback k v)h))}in
 O.current:=Some e;
 let async=ref[]and previous= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun exn->async:=message exn::!async);
 let result=try Lwt.with_value scope(Some 1)(fun()->if public then
  let spec=match args with spec::_->spec|[]->""in `Bool(if original then O.apply_mode spec a else P.apply_mode (checked_modes e.modes) spec a)
  else `Promise(if original then O.run e args else P.run (checked_effects e) args))with exn->`Throw(message exn)in
 let state()=match result with `Bool v->"bool:"^string_of_bool v|`Throw e->"throw:"^e|`Promise p->match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^message e|Lwt.Sleep->"sleep"in
 let states=ref[state()]in
 while not(Queue.is_empty pending)do let wake=Queue.take pending in(try Lwt.with_value scope(Some 2)wake with exn->events:=("wake:"^message exn)::!events);states:=state()::!states done;
 (match result with `Promise p when Lwt.is_sleeping p->Lwt.cancel p|_->());states:=state()::!states;
 let kind(n:V.node)=match n.kind with V.Dir _->"dir"|V.Symlink _->"link"|_->"file"in
 let nodes=List.map(fun(n:V.node)->n.ino,n.mode,kind n)(root::a::b::c::nested::List.rev !dummy_nodes)in
 let names h=List.sort compare(Hashtbl.fold(fun k v out->(k,v.V.ino)::out)h[])in
 let raw=Option.map(fun p->match Lwt.state p with Lwt.Return()->"return"|Lwt.Fail exn->"fail:"^message exn|Lwt.Sleep->"sleep")!raw in
 let answer=List.rev !states,List.rev !events,List.rev !outputs,nodes,names table,names other,!V.next_ino,args,List.rev !async,raw in
 Lwt.async_exception_hook:=previous;answer,!ordinal
let check ?fault ?vfs ?mutation ?mode public args=
 let old,n=run ?fault ?vfs ?mutation ?mode true public args and fresh,_=run ?fault ?vfs ?mutation ?mode false public args in
 incr checked;if old<>fresh then begin
  Printf.eprintf"chmod differs #%d public=%b args=%s fault=%d vfs=%b mutation=%d mode=%d\n" !checked public(String.concat"|"args)(Option.value fault~default:(-1))(Option.value vfs~default:false)(Option.value mutation~default:0)(Option.value mode~default:0);
  let show(s,e,o,n,_,_,_,_,_,_)=List.iter prerr_endline s;List.iter prerr_endline e;List.iter(fun s->Printf.eprintf"ERR:%S\n"s)o;List.iter(fun(i,m,k)->Printf.eprintf"NODE %d %o %s\n"i m k)n in
  show old;prerr_endline"NEW";show fresh;failwith"chmod mismatch"end;n
let specs=["";"755";"000";"7777";"-1";"0o777";"7_5_5";"777777777777777777777";"u+x";"g-w";"o=r";"a=rwX";"u+s,g+s,o+t";"u+x,bad";"u+x,";",a+x";"+";"=";"-";"u=ignored";"ugoa+XrX";"a+?x";"\000\255";"r+x"]
let ()=
 List.iter(fun spec->for mutation=0 to 6 do ignore(check ~mutation true[spec]);ignore(check ~mutation false["-R";spec;"root";"bad";"a"])done)specs;
 List.iter(fun(public,args)->List.iter(fun mode->let n=check ~mode public args in for fault=0 to n do ignore(check ~mode ~fault public args);ignore(check ~mode ~fault ~vfs:true public args)done)[0;3;5])
  [true,["ugoa+XrX,g=x"];false,["-R";"u+X,g-w";"root";"a"];false,["bad";"root";"bad"];false,[]];
 let rng=Random.State.make[|0xc4;0x2026|]and chars="ugoa+-=rwxXst?01234567,_\000\255"in
 for _=1 to 10000 do let spec=String.init(Random.State.int rng 30)(fun _->chars.[Random.State.int rng(String.length chars)])in
  let mutation=Random.State.int rng 7 in ignore(check ~mutation true[spec]);
  ignore(check ~mutation ~mode:(Random.State.int rng 6)false["--recursive";spec;"root";"bad";"a"])
 done;
 Printf.printf"shell chmod: %d result/mutation/native callback/fault/cancel comparisons passed\n%!" !checked
let apply_plain original spec node=
 if original then begin O.current:=Some(native~resolve:(fun _->node)~stderr:(fun _->Lwt.return_unit));O.apply_mode spec node end
 else P.apply_mode (checked_modes native_modes) spec node
let ()=
 let specs=[String.make(1024*1024)'u'^"+x";"a+"^String.make(1024*1024)'X';String.concat","(List.init 100001(fun _->"u+r"))]in
 List.iteri(fun index spec->List.iter(fun original->
  let node=V.new_file""in node.V.mode<-0;
  Gc.full_major();let before=Gc.allocated_bytes()and start=Sys.time()in
  let okay=apply_plain original spec node in let allocated=Gc.allocated_bytes()-.before in
  let expected=if index=0 then 0o100 else if index=1 then 0 else 0o400 in
  if not okay || node.mode<>expected then failwith"large mode parser changed result";
  Printf.printf"shell chmod long case=%d original=%b bytes=%d allocation=%.0f seconds=%.4f\n%!"index original(String.length spec)allocated(Sys.time()-.start);
  if allocated>float_of_int(1024*String.length spec+65536)then failwith"mode parser amplified whole input or rebuilt accumulated text"
 )[true;false])specs;
 List.iter(fun width->
  let nodes=Array.init width(fun _->let n=V.new_file""in n.V.mode<-0o755;n)in
  let table=Hashtbl.create width in Array.iteri(fun i node->Hashtbl.add table(string_of_int i)node)nodes;
  let root=V.mk(V.Dir table)0o755 in
  List.iter(fun original->
   Array.iter(fun n->n.V.mode<-0o755)nodes;root.mode<-0o755;
   let e=native~resolve:(fun _->root)~stderr:(fun _->assert false)in O.current:=Some e;
   let status=Lwt_main.run(if original then O.run e["-R";"700";"root"]else P.run (checked_effects e)["-R";"700";"root"])in
   if status<>0 || root.mode<>0o700 || Array.exists(fun n->n.V.mode<>0o700)nodes then failwith"wide recursion lost nodes"
  )[true;false]
 )[100001];
 let depth=5000 in
 let leaf=V.new_file""in let nodes=ref[leaf]and root=ref leaf in
 for _=1 to depth do let table=Hashtbl.create 1 in Hashtbl.add table"child" !root;let n=V.mk(V.Dir table)0o755 in root:=n;nodes:=n::!nodes done;
 List.iter(fun original->
  List.iter(fun n->n.V.mode<-0o755)!nodes;
  let e=native~resolve:(fun _-> !root)~stderr:(fun _->assert false)in O.current:=Some e;
  if Lwt_main.run(if original then O.run e["-R";"700";"root"]else P.run (checked_effects e)["-R";"700";"root"])<>0 || List.exists(fun n->n.V.mode<>0o700)!nodes then failwith"deep recursive mode application changed"
 )[true;false];
 Printf.printf"shell chmod: 1MiB mode cursors,100001 clauses/children,5000-level tree passed\n%!"
let ()=
 let bounded_cycle original=
  let table=Hashtbl.create 1 in let node=V.mk(V.Dir table)0 in Hashtbl.add table"cycle"node;
  let callbacks=ref 0 in
  let e=native~resolve:(fun _->node)~stderr:(fun _->assert false)in
  let e={e with A.iter=(fun callback table->incr callbacks;if !callbacks=65 then raise(Fault"native-cycle-prefix");Hashtbl.iter callback table)}in O.current:=Some e;
  let state=try match Lwt.state(if original then O.run e["-R";"u+x";"root"]else P.run (checked_effects e)["-R";"u+x";"root"])with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail exn->"fail:"^message exn|Lwt.Sleep->"sleep"with exn->"throw:"^message exn in
  !callbacks,node.V.mode,state in
 if bounded_cycle true<>bounded_cycle false then failwith"cyclic native iteration fault prefix changed";
 Printf.printf"shell chmod: cyclic tree native-fault prefix passed without policy fuel\n%!"
let ()=
 let unsafe_case original variant=
  let node=V.new_file""in node.V.mode<-0o777;
  let spec=Bytes.to_string(Bytes.of_string(if variant=0 then"a+rr"else if variant=1 then"u+r"else"755"))in
  let phase=ref 0 in
  let modes={native_modes with
   A.integer=(fun text->if variant=2 then Bytes.fill(Bytes.unsafe_of_string spec)0 3 '0';int_of_string_opt text);
   get=(fun text index->let c=String.get text index in
    if variant=1&&index=1&& !phase<2 then(begin Bytes.set(Bytes.unsafe_of_string text)index(if !phase=0 then '-'else '?');incr phase end);c);
   fold=(fun callback initial text->String.fold_left(fun before c->if variant=0&& !phase=0 then(begin incr phase;Bytes.set(Bytes.unsafe_of_string text)1 'x'end);callback before c)initial text)}in
  let base=native~resolve:(fun _->node)~stderr:(fun _->assert false)in let e={base with A.modes}in O.current:=Some e;
  let result=if original then O.apply_mode spec node else P.apply_mode (checked_modes modes) spec node in result,node.V.mode,spec,!phase in
 List.iter(fun variant->if unsafe_case true variant<>unsafe_case false variant then failwith"unsafe mode input/copy/live-byte semantics changed")[0;1;2];
 Printf.printf"shell chmod: unsafe spec/parser-copy/operator/perms aliases passed\n%!"
let[@inline never] raw_output_resources original args=
 Hashtbl.reset(V.entries V.root);V.install"/a"(V.new_file"abc");
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return None)()in
 let raw,waker=Lwt.task()in let payload=Bytes.make(1024*1024)'p'in
 let out={Shell.o=(fun _->ignore(Sys.opaque_identity payload);Lwt.return_unit);e=(fun _->raw)}in
 let out_weak=Weak.create 1 and payload_weak=Weak.create 1 in Weak.set out_weak 0(Some out);Weak.set payload_weak 0(Some payload);
 let e=native~resolve:(fun path->fst(V.resolve~cwd:"/"path))~stderr:out.e in
 let promise=if original then O.run_raw e args out else Shell.command io("chmod"::args)~stdin:(fun()->Lwt.return"")out in
 O.current:=Some e;
 out_weak,payload_weak,promise,raw,waker
let ()=
 List.iter(fun args->List.iter(fun cancel->
  let observe original=
   let out,payload,promise,raw,waker=raw_output_resources original args in
   if not(Lwt.is_sleeping promise)then failwith"raw chmod error was not pending";
   Gc.full_major();Gc.full_major();let during=Weak.check out 0,Weak.check payload 0 in
   if cancel then Lwt.cancel promise else Lwt.wakeup waker();
   let state=match Lwt.state promise with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail exn->"fail:"^message exn|Lwt.Sleep->"sleep"in
   Gc.full_major();Gc.full_major();let after=Weak.check out 0,Weak.check payload 0 in
   ignore(Sys.opaque_identity raw);during,after,state in
  let old=observe true and fresh=observe false in
  if old<>fresh then failwith"actual chmod command/raw-original output record/payload lifetime changed";
  let during,after,_=old in if during<>(true,true)||after<>(false,false)then failwith"raw chmod output lifetime guard lost its witness"
 )[false;true])[["u+x,bad";"/a";"/a"];["no-mode";"/a"];["755";"bad";"/a"]];
 Printf.printf"shell chmod: actual command/raw-original output record/payload Weak lifetime+settle/cancel passed\n%!"
let ()=
 List.iter(fun directory->List.iter(fun initial->List.iter(fun spec->
  let node=if directory then V.mk(V.Dir(Hashtbl.create 1))initial else V.new_file""in node.V.mode<-initial;
  O.current:=Some(native~resolve:(fun _->node)~stderr:(fun _->assert false));
  let okay=O.apply_mode spec node in let old=okay,node.V.mode in
  node.mode<-initial;let okay=Shell.apply_mode spec node in let fresh=okay,node.V.mode in
  if old<>fresh then failwith"public Shell.apply_mode API differs on signed/permission fields"
 )specs)[min_int;-1;0;0o100;0o755;0o7777;max_int])[false;true];
 let resize original=
  V.next_ino:=10;
  let table=Hashtbl.create~random:false 1 in
  let nodes=Array.init 2000(fun _->V.new_file"")in
  for i=0 to 19 do Hashtbl.add table(string_of_int i)nodes.(i)done;
  let root=V.mk(V.Dir table)0o755 and changed=ref false and seen=ref[]in
  let e=native~resolve:(fun _->root)~stderr:(fun _->assert false)in
  let e={e with A.iter=(fun f h->Hashtbl.iter(fun key node->seen:=key::!seen;
   if not !changed then(begin changed:=true;Hashtbl.remove table key;for i=20 to 1999 do Hashtbl.replace table(string_of_int i)nodes.(i)done end);
   f key node)h)}in O.current:=Some e;
  let status=Lwt_main.run(if original then O.run e["-R";"700";"root"]else P.run (checked_effects e)["-R";"700";"root"])in
  status,List.rev !seen,Array.map(fun n->n.V.mode)nodes,Hashtbl.length table in
 if resize true<>resize false then failwith"reentrant native Hashtbl resize traversal changed";
 Printf.printf"shell chmod: public API signed masks and reentrant table resize passed\n%!"

let () =
 let error = Fault (String.make 16384 'x') in
 let node = V.new_file "original" in
 let failing = {native_modes with A.read=(fun actual -> assert (actual == node); raise error)} in
 let run apply =
  try ignore (apply "a+r" node); false with caught -> caught == error
 in
 if not (run (A.apply_mode failing) && run (P.apply_mode (checked_modes failing))) then
  failwith "mode provider changed node or exception identity";
 print_endline "PASS: frozen mode preserves custom exception identity and live node alias."
