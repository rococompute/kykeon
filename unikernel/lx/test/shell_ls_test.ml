open Lwt.Infix
module P=Shell_ls
module A=Shell_ls_adapter
module O=Ocaml_shell_ls_reference
exception Primitive_fault of int
exception Driver_failure of string
let reject_driver = function Driver_failure _ as error -> raise error | _ -> ()
let context=Lwt.new_key()
let checked=ref 0
let checked_run (runtime : ('node,'float,'reference) A.runtime) ~resolve ~is_vfs_error args =
 P.run {P.native=runtime.native;stdout=runtime.stdout;stderr=runtime.stderr;
   make_first=runtime.make_first;get_first=runtime.get_first;put_first=runtime.put_first}
   resolve is_vfs_error args

let perms=Shell.perm_bits
let timestamp node=Int64.bits_of_float node.Vfs.mtime
let reset()=Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 16)
let setup fixture=
 reset();let nodes=ref[]in
 let register node=nodes:=node::!nodes;node in
 let file name amount=let node=register(Vfs.mk(Vfs.File{data=Vfs.Disk{off=0;size=amount}})0o641)in Vfs.install name node;node in
 let dir name=let node=Vfs.mkdir_p name in nodes:=node::!nodes;node in
 let root=dir"/tree"in
 let a=file"/tree/a"1024 and b=file"/tree/b"1048576 and hidden=file"/tree/.hidden"13 in
 let sub=dir"/tree/sub"in ignore(file"/tree/sub/nested"31);
 let link=register(Vfs.mk(Vfs.Symlink"../target")0o777)in Vfs.install"/tree/link"link;
 let target=file"/target"7 in ignore(file"/other"19);
 let chr=register(Vfs.mk(Vfs.Chr"tty")0o660)in Vfs.install"/tree/char"chr;
 let builtin=register(Vfs.mk(Vfs.Builtin"noop")0o755)in Vfs.install"/tree/builtin"builtin;
 let nodes=List.rev !nodes in List.iteri(fun i node->node.Vfs.mtime<-float_of_int(i mod 4);node.Vfs.nlink<-i-2)nodes;
 if fixture mod 8=1 then(match root.kind with Vfs.Dir table->Hashtbl.add table""target|_->());
 if fixture mod 8=2 then(a.kind<-Vfs.File{data=Vfs.Disk{off=0;size=max_int}};b.kind<-Vfs.File{data=Vfs.Disk{off=0;size=min_int}};a.nlink<-min_int;b.nlink<-max_int);
 if fixture mod 8=3 then(a.mtime<-nan;b.mtime<-infinity;hidden.mtime<-neg_infinity;sub.mtime<- -0.);
 if fixture mod 8=4 then(a.kind<-Vfs.Dir(Hashtbl.create 2);b.mode<-0o777;link.mode<-0);
 if fixture mod 8=5 then(a.kind<-Vfs.File{data=Vfs.Disk{off=0;size=1023}};b.kind<-Vfs.File{data=Vfs.Disk{off=0;size=1048575}});
 if fixture mod 8=6 then(a.kind<-Vfs.File{data=Vfs.Disk{off=0;size=(-1)}};b.kind<-Vfs.File{data=Vfs.Disk{off=0;size=0}};link.kind<-Vfs.Symlink "");
 if fixture mod 8=7 then(match root.kind with Vfs.Dir table->Hashtbl.add table "a\000b"a;Hashtbl.add table "\255weird\n"b;Hashtbl.add table "."root;Hashtbl.add table ".."sub|_->());
 root,a,b,sub,link,nodes
let run_world engine args ~fixture ~fault ~phase ~mutation=
 let root,a,b,sub,link,nodes=setup fixture in
 let events=ref[]and remaining=ref fault and pending=Queue.create()and output=Buffer.create 64 and errors=Buffer.create 64 in
 let log event=events:=(event,Lwt.get context)::!events;match !remaining with None->()|Some 0->raise(Primitive_fault phase)|Some n->remaining:=Some(n-1)in
 let mutate where=
  if mutation=1 && where="stderr"then(a.Vfs.mtime<-99.;b.kind<-Vfs.File{data=Vfs.Disk{off=0;size=777}});
  if mutation=2 && where="stdout"then(match root.Vfs.kind with Vfs.Dir table->Hashtbl.replace table"new"(Vfs.new_file"new")|_->());
  if mutation=3 && where="join"then(link.Vfs.kind<-Vfs.Chr"changed";a.mode<-0o777;b.nlink<-42);
  if mutation=4 && where="time"then(link.kind<-Vfs.Symlink"late";b.mode<-0;a.nlink<-17);
  if mutation=5 && where="perms"then(a.kind<-Vfs.Dir(Hashtbl.create 1);sub.kind<-Vfs.File{data=Vfs.Disk{off=0;size=17}});
  if mutation=6 && where="stdout"then(match sub.kind with Vfs.Dir table->Hashtbl.reset table;Hashtbl.add table"late"(Vfs.new_file"late")|_->())
 in
 let output_effect where buffer text=
  log(where^":"^String.escaped text);mutate where;
  let complete()=Buffer.add_string buffer text in
  match phase mod 6 with
  |0->complete();Lwt.return_unit
  |1->let promise,wake=Lwt.wait()in Queue.add(fun()->complete();Lwt.wakeup wake())pending;promise
  |2->Lwt.fail(Failure"output rejected")
  |3->let promise,wake=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn wake(Failure"output rejected"))pending;promise
  |4->raise(Failure"output sync throw")
  |_->let promise,wake=Lwt.task()in Queue.add(fun()->Lwt.cancel promise;ignore wake)pending;promise
 in
 let base=P.native_observations perms Findx.ls_time in
 let id node=string_of_int node.Vfs.ino in
 let native={base with P.permissions=(fun node->log("perms:"^id node);mutate"perms";perms node);
  time=(fun time->log("time:"^Int64.to_string(Int64.bits_of_float time));mutate"time";Findx.ls_time time);
  size=(fun node->log("size:"^id node);Vfs.size node);
  entries=(fun node->log("entries:"^id node);Cmd.sorted_entries node);
  join=(fun display name->log("join:"^display^":"^name);mutate"join";Cmd.join display name);
  stable_sort=(fun compare entries->log"sort";List.stable_sort(fun(a,x)(b,y)->log("compare:"^a^":"^b);compare(a,x)(b,y))entries);
 }in
 let runtime={A.native;stdout=output_effect"stdout"output;stderr=output_effect"stderr"errors;
 make_first=(fun flag->log("make-first:"^string_of_bool flag);ref flag);
 get_first=(fun handle->log"get-first";!handle);put_first=(fun handle flag->log("put-first:"^string_of_bool flag);handle:=flag)}in
 let resolve path=log("resolve:"^path);fst(Vfs.resolve~cwd:"/"path)in
 let is_vfs_error=function Vfs.Err _->true|_->false in
 let immediate=ref""in
 let result=try
  let promise=Lwt.with_value context(Some"initial")(fun()->engine runtime~resolve~is_vfs_error args)in
  immediate:=(match Lwt.state promise with Lwt.Sleep->"sleep"|Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->reject_driver e;"fail:"^Printexc.to_string e);
  let limit=ref 0 in while Lwt.is_sleeping promise &&not(Queue.is_empty pending)do incr limit;if !limit>1000 then raise(Driver_failure "pending loop");Lwt.with_value context(Some"resume")(Queue.take pending)done;
  (match Lwt.state promise with Lwt.Return n->`Return n|Lwt.Fail e->reject_driver e;`Fail(Printexc.to_string e)|Lwt.Sleep->`Sleep)
 with Driver_failure _ as error->raise error
 | error->immediate:="throw";`Throw(Printexc.to_string error)in
 let shape node=node.Vfs.ino,node.mode,node.nlink,timestamp node,(match node.kind with Vfs.Dir table->`Dir(List.sort compare(List.of_seq(Hashtbl.to_seq table)|>List.map(fun(k,v)->k,v.Vfs.ino)))|Vfs.File{data=Vfs.Disk{off;size}}->`Disk(off,size)|Vfs.File{data=Vfs.Mem{b;size}}->`Memory(Bytes.to_string b,size)|Vfs.Symlink s->`Link s|Vfs.Chr s->`Chr s|Vfs.Builtin s->`Builtin s)in
 let seen=Hashtbl.create 32 and reachable=ref[]in
 let rec discover node=if not(Hashtbl.mem seen node.Vfs.ino)then(Hashtbl.add seen node.ino();reachable:=node::!reachable;match node.kind with Vfs.Dir table->List.iter(fun(_,child)->discover child)(List.sort(fun(a,_)(b,_)->compare a b)(List.of_seq(Hashtbl.to_seq table)))|_->())in
 List.iter discover(Vfs.root::nodes);
 result,!immediate,Buffer.contents output,Buffer.contents errors,List.rev !events,List.map shape(List.rev !reachable)
(* A broken driver is never a native exception outcome, even when Lwt turns
   a callback throw into a rejected promise. *)
let ()=
 let expect label engine=
  let escaped=try ignore(run_world engine [] ~fixture:0 ~fault:None ~phase:1 ~mutation:0);false
   with Driver_failure _->true in
  if not escaped then failwith("ls observer swallowed driver failure: "^label)in
 expect "synchronous" (fun _ ~resolve:_ ~is_vfs_error:_ _->raise(Driver_failure "synchronous"));
 expect "rejected" (fun _ ~resolve:_ ~is_vfs_error:_ _->Lwt.fail(Driver_failure "rejected"));
 expect "queued callback" (fun runtime ~resolve:_ ~is_vfs_error:_ _->runtime.A.stdout "probe" >>=fun()->raise(Driver_failure "callback"));
 expect "pending-loop limit" (fun runtime ~resolve:_ ~is_vfs_error:_ _->
  let rec repeat count=if count=0 then Lwt.return 0 else runtime.A.stdout "probe" >>=fun()->repeat(count-1)in repeat 1002);
 Printf.printf"PASS: ls observer propagates synchronous/rejected/queued/loop driver failures outside native outcomes\n%!"
let check ?(fixture=0)?fault?(phase=0)?(mutation=0)args=
 incr checked;let old=run_world O.run args~fixture~fault~phase~mutation and fresh=run_world checked_run args~fixture~fault~phase~mutation in
 if old<>fresh then failwith(Printf.sprintf"ls mismatch #%d args=%s fixture=%d phase=%d mutation=%d fault=%s\nold=%s\nnew=%s"!checked(String.concat","args)fixture phase mutation(match fault with None->"none"|Some n->string_of_int n)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let live slot=Gc.full_major();Gc.full_major();Weak.check slot 0
let io()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()
let raw_or_production actual io out args=if actual then Shell.command io("ls"::args)~stdin:Cmd.no_input out else O.raw io out args
let output_lifetime ?(cancel=false) actual=
 reset();ignore(Vfs.mkdir_p"/tree");
 let start()=
  let io=io()and pending=Queue.create()in let peer=ref 42 in
  let out={Shell.o=(fun _->let promise,wake=Lwt.task()in Queue.add wake pending;promise);
   e=(fun _->ignore(Sys.opaque_identity !peer);Lwt.return_unit)}in
  let io_slot=weak io and out_slot=weak out and peer_slot=weak peer in
  let promise=raw_or_production actual io out["/tree"]in
  promise,pending,io_slot,out_slot,peer_slot in
 let promise,pending,io_slot,out_slot,peer_slot=start()in
 let initial=live io_slot,live out_slot,live peer_slot in
 if cancel then(Lwt.cancel promise;Queue.clear pending);
 while Lwt.is_sleeping promise &&not(Queue.is_empty pending)do Lwt.wakeup(Queue.take pending)()done;
 let final=live io_slot,live out_slot,live peer_slot in initial,final,Lwt.state promise
let children_lifetime ?(cancel=false) actual=
 reset();let parent=Vfs.mkdir_p"/tree"in
 let start()=
  let child_file=Vfs.new_file"file"and child_dir=Vfs.mk(Vfs.Dir(Hashtbl.create 2))0o755 in
  Vfs.add parent"file"child_file;Vfs.add parent"dir"child_dir;
  let file_slot=weak child_file and dir_slot=weak child_dir in
  let pending=Queue.create()and calls=ref 0 in
  let out={Shell.o=(fun _->incr calls;if !calls=2 then(match parent.kind with Vfs.Dir table->Hashtbl.reset table|_->());
   let promise,wake=Lwt.task()in Queue.add wake pending;promise);e=(fun _->Lwt.return_unit)}in
  let promise=raw_or_production actual(io())out["/tree"]in
  promise,pending,file_slot,dir_slot in
 let promise,pending,file_slot,dir_slot=start()in
 Lwt.wakeup(Queue.take pending)();
 let during=live file_slot,live dir_slot in
 if cancel then(Lwt.cancel promise;Queue.clear pending);
 while Lwt.is_sleeping promise &&not(Queue.is_empty pending)do Lwt.wakeup(Queue.take pending)()done;
 during,(live file_slot,live dir_slot),Lwt.state promise
let lifetimes()=
 let old=output_lifetime false and fresh=output_lifetime true in
 if old<>fresh then failwith"ls output record/io lifetime differs from raw original";
 (match old with ((false,true,true),(false,false,false),Lwt.Return 0)->()|_->failwith"unexpected raw output capability lifetime");
 let old=children_lifetime false and fresh=children_lifetime true in
 if old<>fresh then failwith"ls pending child snapshot lifetime differs from raw original";
 (match old with ((false,true),(false,false),Lwt.Return 0)->()|_->failwith"unexpected raw child snapshot lifetime");
 let old=output_lifetime~cancel:true false and fresh=output_lifetime~cancel:true true in
 if old<>fresh then failwith"ls cancelled output record/io lifetime differs from raw original";
 (match old with ((false,true,true),(false,false,false),Lwt.Fail Lwt.Canceled)->()|_->failwith"unexpected raw cancelled output capability lifetime");
 let old=children_lifetime~cancel:true false and fresh=children_lifetime~cancel:true true in
 if old<>fresh then failwith"ls cancelled child snapshot lifetime differs from raw original";
 (match old with ((false,true),(false,false),Lwt.Fail Lwt.Canceled)->()|_->failwith"unexpected raw cancelled child snapshot lifetime");
 Printf.printf"ls: raw/actual-command output record, peer capability, io and child snapshot settle/cancel lifetimes passed\n%!"
let ()=if Array.length Sys.argv=2 &&Sys.argv.(1)="--lifetimes"then(lifetimes();exit 0)
let ()=if Array.length Sys.argv=3 &&Sys.argv.(1)="--heap-row"then begin
 let amount=int_of_string Sys.argv.(2)in let target=String.make amount 'x'in
 let node=Vfs.mk(Vfs.Symlink target)0o777 in
 let native=P.native_observations perms Findx.ls_time in let state,_=P.parse_options["-l"]in
 Gc.full_major();let before=Gc.allocated_bytes()in let text=P.line native state("name",node)in let allocated=Gc.allocated_bytes()-.before in
 if String.length text<amount ||allocated>float_of_int(8*amount+4194304)then failwith"ls row allocated per-byte lists";
 Printf.printf"ls row heap: bytes=%d allocated=%.0f\n%!"amount allocated;exit 0
end
let aliases()=
 let node=Vfs.new_file"x"and display=Bytes.to_string(Bytes.of_string"")and name=Bytes.to_string(Bytes.of_string"sub")in
 let native=P.native_observations perms Findx.ls_time in let state,_=P.parse_options[]in
 let first=name,node in let second="other",node in let entries=[first;second]in
 if List.hd(P.filter_visible_go native state entries[])!=first then failwith"ls visible filter reconstructed pair";
 if List.hd(P.order native state entries)!=first then failwith"ls default order reconstructed pair";
 let by_size,_=P.parse_options["-S"]in
 let sorted=P.order native by_size entries in
 if List.hd sorted!=first ||List.hd(List.tl sorted)!=second then failwith"ls stable sort reconstructed pairs or reordered equal sizes";
 let directory=Vfs.mk(Vfs.Dir(Hashtbl.create 1))0o755 in
 (match P.subdirectories_go native display[name,directory][]with[(joined,same)]when joined==name &&same==directory->()|_->failwith"ls empty display join identity changed");
 let resolve _=Some node in let path=Bytes.to_string(Bytes.of_string"unique")in
 match P.resolve_go resolve[path][]with[(same,Some found)]when same==path&&found==node->()|_->failwith"ls resolved path/node identity changed"
let mutable_strings()=
 let invoke engine=
  reset();let target=Bytes.of_string"original"and name=Bytes.of_string"/link"and clock=Bytes.of_string"clock"in
  let node=Vfs.mk(Vfs.Symlink(Bytes.unsafe_to_string target))0o777 in Vfs.install"/link"node;
  let events=ref[]and output=Buffer.create 64 in let base=P.native_observations perms Findx.ls_time in
  let native={base with P.time=(fun _->events:="time"::!events;Bytes.set target 0 'X';node.kind<-Vfs.Chr"late";Bytes.unsafe_to_string clock);
   permissions=(fun value->events:="permissions"::!events;Bytes.set clock 0 'Y';Bytes.set name 1 'L';perms value)}in
  let runtime={A.native;stdout=(fun text->Buffer.add_string output text;Lwt.return_unit);stderr=(fun _->Lwt.return_unit);make_first=ref;get_first=(!);put_first=(:=)}in
  let promise=engine runtime~resolve:(fun _->node)~is_vfs_error:(fun _->false)["-lF";Bytes.unsafe_to_string name]in
  Lwt.state promise,Buffer.contents output,List.rev !events in
 let old=invoke O.run and fresh=invoke checked_run in if old<>fresh then failwith"ls mutable row snapshots differ";
 let _,text,_=old in
 if not(Cmd.ends_with"/Link@ -> original\n"text)||not(String.contains text 'Y')then failwith"ls mutable row test did not exercise native snapshots";
 let native=P.native_observations perms Findx.ls_time in let state,_=P.parse_options[]in
 let text=Bytes.of_string"before"and written=ref false and observed=ref None in
 let runtime={A.native;stdout=(fun value->observed:=Some value;Lwt.return_unit);stderr=(fun _->Lwt.return_unit);make_first=ref;get_first=(!);
  put_first=(fun handle value->written:=true;Bytes.set text 0 'A';handle:=value)}in
 let promise=A.show runtime(P.show_ready state false(ref true)"display"(Bytes.unsafe_to_string text)[])in
 match Lwt.state promise,!observed with Lwt.Return(),Some value when !written&&value="Aefore"&&value!=Bytes.unsafe_to_string text->()|_->failwith"ls output concatenation did not follow flag write"
let cyclic_prefix()=
 let invoke actual=
  reset();let root=Vfs.mkdir_p"/cycle"in Vfs.add root"self"root;
  let outputs=ref[]and calls=ref 0 in let out={Shell.o=(fun text->incr calls;outputs:=text::!outputs;if !calls=7 then Lwt.fail(Failure"test stops cyclic traversal")else Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  let promise=raw_or_production actual(io())out["-R";"/cycle"]in
  (match Lwt.state promise with Lwt.Fail error->Printexc.to_string error|_->"unexpected"),List.rev !outputs in
 if invoke false<>invoke true then failwith"ls cyclic traversal callback prefix changed"
let ()=
 aliases();lifetimes();mutable_strings();cyclic_prefix();
 let arguments=[[];["/tree"];["-a";"/tree"];["-A";"/tree"];["-l";"/tree"];["-lhF";"/tree"];["-R";"/tree"];["-alR";"/tree"];["-tSr";"/tree"];["-Sl";"/tree"];["-dFl";"/tree"];["/missing"];["/missing";"/tree";"/target";"/other"];["-rF";"/tree/b";"/tree/a";"/tree/link"];["--";"-x"];["-p";"/tree"];["-n";"/tree"];["-g";"/tree"];["-o";"/tree"]]in
 List.iter(fun args->for fixture=0 to 7 do for mutation=0 to 6 do check~fixture~mutation args done done)arguments;
 List.iter(fun args->for phase=0 to 5 do for fault=0 to 90 do check~phase~fault args done done)arguments;
 let random=Random.State.make[|991;42;6553|]in
 let atoms=[|"-a";"-A";"-l";"-n";"-g";"-o";"-F";"-p";"-d";"-R";"-h";"-t";"-S";"-r";"--";"-";"-blah";"/tree";"/tree/sub";"/target";"/tree/link";"/missing";"";"/other";"/tree/.hidden"|]in
 for _=1 to 6000 do let args=List.init(Random.State.int random 9)(fun _->atoms.(Random.State.int random(Array.length atoms)))in
  check~fixture:(Random.State.int random 8)~mutation:(Random.State.int random 7)~phase:(Random.State.int random 6)args done;
 for i=0 to 2399 do check~fixture:(i mod 8)~mutation:(i mod 7)~phase:(i mod 6)~fault:(i mod 73)(List.nth arguments(i mod List.length arguments))done;
 let count=20000 in reset();let root=Vfs.mkdir_p"/large"in for i=1 to count do Vfs.add root(string_of_int i)(Vfs.new_file"x")done;
 let invoke engine=let text=Buffer.create 1024 in let out={Shell.o=(fun s->Buffer.add_string text s;Lwt.return_unit);e=(fun _->Lwt.return_unit)}in let promise=raw_or_production engine(io())out["-Sr";"/large"]in Lwt.state promise,Buffer.contents text in
 if invoke false<>invoke true then failwith"ls large flat listing differs";
 Printf.printf"ls: %d values/errors/phases/ordered faults/mutations plus aliases, lifetimes and 20,000-entry listing passed\n%!"!checked

let () =
 let fault = Primitive_fault 188 in
 let run execute =
  let native = P.native_observations perms Findx.ls_time in
  let runtime : (Vfs.node,float,bool ref) A.runtime = {
   native;stdout=(fun _ -> Lwt.return_unit);stderr=(fun _ -> Lwt.return_unit);
   make_first=ref;get_first=(!);put_first=(:=);
  } in
  try ignore (execute runtime ~resolve:(fun _ -> raise fault) ~is_vfs_error:(fun _ -> false) ["/tree"]); false
  with error -> error == fault
 in
 if not (run A.run && run checked_run) then failwith "frozen ls resolver changed exception identity or phase";
 print_endline "PASS: frozen ls preserves exact synchronous resolver failure."
