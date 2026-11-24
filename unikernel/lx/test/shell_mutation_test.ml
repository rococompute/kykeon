module P=Shell_mutation
module A=Shell_mutation_adapter
let checked_run e = P.run {
 P.lookup=e.A.lookup;parent=e.parent;absolute=e.absolute;mkdir_p=e.mkdir_p;is_vfs_error=e.is_vfs_error;
 entries=e.entries;member=e.member;find=e.find;node_kind=e.kind;table_length=e.length;
 remove=e.remove;create_table=e.create_table;make_node=e.make_node;now=e.now;mtime=e.mtime;
 install_node=e.add;write=e.write;report=e.report}
module O=Ocaml_shell_mutation_reference
open Lwt.Infix
exception Callback_error of int
let context=Lwt.new_key()
let checks=ref 0
let identify registry value=
 let rec find index=function []->registry:= !registry@[value];index|other::rest->if other==value then index else find(index+1)rest in find 0 !registry
let setup ~mode ~fault ~fault_kind ~mutation ()=
 Vfs.now:=(fun()->17.);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 16);
 let install path node=Vfs.install path node;node in
 let file=install"/file"(Vfs.new_file"abc")in
 let directory=Vfs.mkdir_p"/dir"in
 ignore(Vfs.mkdir_p"/tree/child");ignore(install"/tree/one"(Vfs.new_file"one"));
 ignore(Vfs.mkdir_p"/next");ignore(install"/next/file"(Vfs.new_file"next"));ignore(Vfs.mkdir_p"/next/dir");
 ignore(install"/alias"file);ignore(install"/link"(Vfs.mk(Vfs.Symlink"/file")0o777));
 ignore(install"/broken"(Vfs.mk(Vfs.Symlink"/missing")0o777));
 let nodes=ref[]and tables=ref[]in
 let register(node:Vfs.node)=
  let seen=ref[]in
  let rec visit node=if not(List.exists((==)node)!seen)then begin
   seen:=node::!seen;if not(List.exists((==)node)!nodes)then nodes:= !nodes@[node];
   match node.Vfs.kind with Vfs.Dir h->ignore(identify tables h);Hashtbl.iter(fun _ n->visit n)h|_->()end in visit node
 in register Vfs.root;
 let events=ref[]and pending=Queue.create()and errors=Buffer.create 64 and remaining=ref fault and clock=ref 43. in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let cwd()=io.Shell.state.Shell_state.state_cwd in
 let cd()=io.Shell.state<-Shell_state.with_cwd io.Shell.state"/next"in
 let failure()=match fault_kind mod 4 with 0->Vfs.Err 5|1->Failure"mutation primitive fault"|2->Invalid_argument"mutation primitive fault"|_->Callback_error 37 in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(failure())|Some n->remaining:=Some(n-1)in
 let after event=if fault_kind>=4 then log(event^":written")in
 let nid(node:Vfs.node)=string_of_int node.ino and tid h=string_of_int(identify tables h)in
 Vfs.now:=(fun()->log"native-clock";!clock);
 let asynchronous label body=
  log label;
  let body()=body();if mutation=4 then(cd();clock:=91.);after label in
  match mode with
  |0->body();Lwt.return_unit
  |2->Lwt.fail(Callback_error 8)
  |3->raise(Callback_error 9)
  |_->let p,w=Lwt.task()in Queue.add(fun()->try if mode=4 then Lwt.wakeup_exn w(Callback_error 8)else(body();Lwt.wakeup w())with error->if Lwt.is_sleeping p then Lwt.wakeup_exn w error else raise error)pending;p in
 let effects={A.lookup=(fun path->log("lookup:"^cwd()^":"^path);let value=Vfs.lookup~cwd:(cwd())path in if mutation=1 then cd();value);
  parent=(fun path->log("parent:"^cwd()^":"^path);let value=Vfs.parent~cwd:(cwd())path in if mutation=2 then cd();value);
  absolute=(fun path->log("absolute:"^cwd()^":"^path);let value=Vfs.normalize~cwd:(cwd())path in if mutation=3 then cd();value);
  mkdir_p=(fun path->log("mkdir-p:"^path);let node=Vfs.mkdir_p path in register node;after"mkdir-p";node);
  is_vfs_error=(function Vfs.Err _->true|_->false);
  entries=(fun node->log("entries:"^nid node);let h=Vfs.entries node in ignore(identify tables h);h);
  member=(fun h name->log("member:"^tid h^":"^name);let answer=Hashtbl.mem h name in
    if mutation=5 then (let replacement=Hashtbl.copy h in Hashtbl.replace replacement name directory;Vfs.root.Vfs.kind<-Vfs.Dir replacement);answer);
  find=(fun h name->log("find:"^tid h^":"^name);let node=Hashtbl.find h name in if mutation=6 then Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.copy h);node);
  kind=(fun node->log("kind:"^nid node);match node.Vfs.kind with Vfs.Dir h->P.Directory h|_->P.Other);
  length=(fun h->log("length:"^tid h);Hashtbl.length h);
  remove=(fun h name->log("remove:"^tid h^":"^name);Hashtbl.remove h name;after"remove");
  create_table=(fun size->log("create-table:"^string_of_int size);let h=Hashtbl.create size in ignore(identify tables h);if mutation=7 then clock:=92.;after"create-table";h);
  make_node=(fun h mode->log("make-node:"^tid h^":"^string_of_int mode);let node=Vfs.mk(Vfs.Dir h)mode in register node;after"make-node";node);
  now=(fun()->log"now";!clock);
  mtime=(fun node time->log("mtime:"^nid node^":"^string_of_float time);node.Vfs.mtime<-time;if mutation=8 then clock:=93.;after"mtime");
  add=(fun dir name node->log("add:"^nid dir^":"^name^":"^nid node);Vfs.add dir name node;after"add");
  write=(fun path data->asynchronous("write:"^path^":"^data)(fun()->ignore(Lwt_main.run(Shell.write_path io path data));register Vfs.root));
  report=(fun text->asynchronous("report:"^text)(fun()->Buffer.add_string errors text));
 }in
 let snapshot result initial=
  List.iter register !nodes;
  let node_state(node:Vfs.node)=node.ino,node.mode,node.mtime,node.nlink,(match node.kind with
   |Vfs.Dir h->"dir:"^tid h|Vfs.Symlink target->"symlink:"^target|Vfs.Chr c->"chr:"^c|Vfs.Builtin b->"builtin:"^b
   |Vfs.File{data=Vfs.Mem{b;size}}->"mem:"^string_of_int size^":"^Bytes.to_string b|Vfs.File{data=Vfs.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size)in
  result,initial,List.rev !events,cwd(),!clock,Buffer.contents errors,Vfs.next_ino.contents,
  List.sort compare(List.map node_state !nodes),
  List.map(fun h->List.sort compare(List.of_seq(Hashtbl.to_seq h)|>List.map(fun(name,node)->name,node.Vfs.ino)))!tables
 in
 effects,pending,snapshot,io
let run engine ~mode ~fault ~fault_kind ~mutation operation name args=
 let effects,pending,snapshot,_=setup~mode~fault~fault_kind~mutation()in
 let state p=match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
 let result,initial=try
  let p=Lwt.with_value context(Some 71)(fun()->engine effects operation name args)in let initial=state p in
  if mode=5 then Lwt.cancel p;
  while Lwt.is_sleeping p && not(Queue.is_empty pending)do (Queue.take pending)()done;
  (state p),initial
 with error->"sync:"^Printexc.to_string error,"sync"in
 let value=snapshot result initial in Vfs.now:=(fun()->0.);value
let check ?(mode=0)?fault?(fault_kind=0)?(mutation=0)operation name args=
 incr checks;
 let old=run O.run~mode~fault~fault_kind~mutation operation name args in
 let fresh=run checked_run~mode~fault~fault_kind~mutation operation name args in
 if old<>fresh then failwith(Printf.sprintf"mutation mismatch #%d name=%s mode=%d mutation=%d fault=%s kind=%d args=%s\nold=%s\nnew=%s"!checks name mode mutation(match fault with None->"none"|Some n->string_of_int n)fault_kind(String.concat","args)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let ()=
 let argument_sets=[[];[""];["file"];["alias"];["dir"];["tree"];["new"];["missing/new"];["file/new"];["link"];["broken"];["/"];["."];[".."];["new";"file";"other";"dir";"tree";"missing/new"];["--";"-x"];["-m"];["-m";"700";"new"];["--mode=700";"new"];["-d";"date";"new"];["-r";"file";"new"];["-t";"stamp";"new"];["--";"-d";"x";"new"];["-p";"file/new"];["-p";"new/child";"new/next"]]in
 let commands=[P.Make_directory,"mkdir";P.Remove,"rm";P.Remove,"rmdir";P.Touch,"touch"]in
 List.iter(fun(operation,name)->List.iter(fun args->
  List.iter(fun flags->let args=flags@args in
   check operation name args;
   List.iter(fun mode->check~mode operation name args)[1;2;3;4;5];
   for mutation=1 to 8 do check~mode:1~mutation operation name args done;
   for fault_kind=0 to 7 do
    let _,_,events,_,_,_,_,_,_=run O.run~mode:0~fault:None~fault_kind~mutation:0 operation name args in
    for fault=0 to List.length events do check~fault~fault_kind operation name args done
   done
  )[[];["-p"];["-f"];["-r"];["-R"];["-d"];["-c"];["-rf"];["--parents"]]
 )argument_sets)commands;
 Printf.printf"shell mutation: %d result/state/effect/fault/async/cancellation comparisons passed\n%!"!checks

(* The actual native command bridge is extracted from shell.ml for these cases;
   its primitive wiring is compared against the unmodified original bodies. *)
let native_run engine ~mode ~fault ~fault_kind ~mutation category name args=
 let effects,pending,snapshot,io=setup~mode~fault~fault_kind~mutation()in
 let state p=match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
 let result,initial=try
  let p=Lwt.with_value context(Some 71)(fun()->engine io {Shell.o=(fun _->assert false);e=effects.A.report}category name args)in let initial=state p in
  if mode=5 then Lwt.cancel p;
  while Lwt.is_sleeping p && not(Queue.is_empty pending)do (Queue.take pending)()done;
  state p,initial
 with error->"sync:"^Printexc.to_string error,"sync"in
 let value=snapshot result initial in Vfs.now:=(fun()->0.);value
let ()=
 let count=ref 0 in
 List.iter(fun(category,name)->List.iter(fun args->for mode=0 to 5 do
  List.iter(fun fault->List.iter(fun fault_kind->incr count;
   let old=native_run Ocaml_shell_mutation_native_reference.run~mode~fault~fault_kind~mutation:4 category name args in
   let fresh=native_run Shell_mutation_bindings.run~mode~fault~fault_kind~mutation:4 category name args in
   if old<>fresh then failwith("production mutation bridge mismatch:"^name^":"^String.concat","args)
  )[0;1;4]) [None;Some 0;Some 1;Some 2;Some 3]
 done)[[];["file"];["dir"];["new"];["missing/new"];["new";"file";"other";"dir"];["-p";"new/child"];["-rf";"tree"];["-d";"dir"];["-c";"new"];["-m";"700";"new"];["-d";"date";"new"]])
 [Shell.Command.Builtin_mkdir,"mkdir";Shell.Command.Builtin_rm,"rm";Shell.Command.Builtin_rm,"rmdir";Shell.Command.Builtin_touch,"touch"];
 Printf.printf"shell mutation: %d actual-production/native-original bridge comparisons passed\n%!"!count

let original_prepare operation args=
 let args=match operation with
 |P.Make_directory->let rec strip=function "-m"::_::r->strip r|a::r when Cmd.starts_with"--mode="a->strip r|a::r->a::strip r|[]->[]in strip args
 |P.Touch->let rec strip=function("-d"|"-t"|"-r")::_::r->strip r|a::r->a::strip r|[]->[]in strip args
 |P.Remove->args in Shell.opt_flags args
let ()=
 List.iter(fun size->
  let path=String.make size 'x'in
  List.iter(fun operation->
   let args=["--";path]in
   let measure f=Gc.full_major();let before=Gc.allocated_bytes()in let value=f()in let allocated=Gc.allocated_bytes()-.before in value,allocated in
   let (flags,paths),old_bytes=measure(fun()->original_prepare operation args)in
   let plan,new_bytes=measure(fun()->P.prepare operation"test"args)in
   if flags<>plan.P.flags_of || paths<>plan.P.paths_of || List.hd paths!=path || List.hd plan.P.paths_of!=path then failwith"large path component identity changed";
   if new_bytes>old_bytes+.65536. then failwith"path preparation scanned/materialized pathname";
   Printf.printf"mutation path resource: size=%d old=%.0f source=%.0f shared=true\n%!"size old_bytes new_bytes
  )[P.Make_directory;P.Remove;P.Touch]
 )[16*1024*1024;64*1024*1024]

(* Compare callback retention with the same frozen fold/map scopes. The pending
   output promise outlives the effects owner; only the original captures may live. *)
let retention engine operation name args=
 let pending=ref None and weak=Weak.create 1 in
 let p=(fun()->
  let marker=Bytes.make(1024*1024)'m'in Weak.set weak 0(Some marker);
  let use()=ignore(Sys.opaque_identity marker)in
  let node=ref 0 and table=Hashtbl.create 1 in
  let effects={A.lookup=(fun _->use();None);parent=(fun _->use();node,"child");absolute=(fun s->use();s);mkdir_p=(fun path->use();if path="bad"then raise(Vfs.Err 2);node);
   is_vfs_error=(function Vfs.Err _->true|_->false);entries=(fun _->use();table);member=(fun _ _->use();false);find=(fun _ _->use();node);
   kind=(fun _->use();P.Other);length=(fun _->use();0);remove=(fun _ _->use());create_table=(fun _->use();table);make_node=(fun _ _->use();node);
   now=(fun()->use();0);mtime=(fun _ _->use());add=(fun _ _ _->use());
   write=(fun _ _->use();let p,w=Lwt.task()in pending:=Some w;p);
   report=(fun _->use();let p,w=Lwt.task()in pending:=Some w;p)}in
  engine effects operation name args)()in
 Gc.full_major();Gc.full_major();let retained=Weak.check weak 0 in
 Lwt.cancel p;pending:=None;Gc.full_major();Gc.full_major();let after=Weak.check weak 0 in
 ignore(Sys.opaque_identity p);retained,after
let ()=
 List.iter(fun(operation,name,args)->
  let old=retention O.run operation name args and fresh=retention checked_run operation name args in
  if old<>fresh then failwith"mutation callback retention differs from frozen reference";
  Printf.printf"mutation callback lifetime %s: pending=%b cancelled=%b\n%!"name(fst fresh)(snd fresh)
 )[P.Make_directory,"mkdir",[];P.Make_directory,"mkdir",["-p";"bad"];P.Remove,"rm",["bad"];P.Remove,"rm",["bad";"next"];P.Touch,"touch",["new"];P.Touch,"touch",["new";"next"]]

let ()=List.iter(fun size->let path=String.make size 'x'in
 List.iter(fun(op,source)->
  let args=[path]in Gc.full_major();let before=Gc.allocated_bytes()in let result=source args in let allocated=Gc.allocated_bytes()-.before in
  if List.hd result!=path || allocated>65536. then failwith"mutation stripper copies plain pathname";
  Printf.printf"mutation plain stripper: %s size=%d allocated=%.0f shared=true\n%!"op size allocated
 )["mkdir",P.strip_mkdir;"touch",P.strip_touch]
 )[16*1024*1024;64*1024*1024]

(* Snapshot witnesses: newly attached and aliased descendants must be observed,
   rather than stopping at a previously seen root or reused inode. *)
let ()=
 let _,_,snapshot,_=setup~mode:0~fault:None~fault_kind:0~mutation:0()in
 let before=snapshot "ok" "ok" in
 let node=Vfs.new_file"new-data"in Vfs.install"/dir/new"node;
 let attached=snapshot "ok" "ok"in if before=attached then failwith"snapshot hides new child";
 node.Vfs.mode<-0o711;let changed=snapshot "ok" "ok"in if attached=changed then failwith"snapshot hides new child metadata";
 let alias=Option.get(Vfs.lookup~cwd:"/""/alias")in alias.Vfs.mtime<-89.;
 if changed=snapshot "ok" "ok"then failwith"snapshot hides alias target metadata";
 Vfs.now:=(fun()->0.);Printf.printf"mutation snapshot: attachment/metadata/alias witnesses passed\n%!"

let ()=
 let original_mkdir args=let rec strip=function "-m"::_::r->strip r|a::r when Cmd.starts_with"--mode="a->strip r|a::r->a::strip r|[]->[]in strip args in
 let original_touch args=let rec strip=function("-d"|"-t"|"-r")::_::r->strip r|a::r->a::strip r|[]->[]in strip args in
 let grammar=ref 0 in
 for a=0 to 255 do for b=0 to 255 do
  let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in
  let args=[text;"-m";"700";"--mode="^text;"-d";text;"-r";text;"-t"]in
  if original_mkdir args<>P.strip_mkdir args || original_touch args<>P.strip_touch args then failwith"byte argument grammar mismatch";
  incr grammar
 done done;
 let random=Random.State.make[|712;98|]in
 let candidates=[|"file";"dir";"tree";"new";"missing/new";".";"..";"/";"-p";"-f";"-r";"-R";"-d";"-c";"--";"-m";"700";"--mode=007";"-t";"-x";"";"-rf";"-";"-u";"next/../new"|]in
 for index=0 to 2047 do
  let operation,name=match index mod 4 with 0->P.Make_directory,"mkdir"|1->P.Remove,"rm"|2->P.Remove,"rmdir"|_->P.Touch,"touch"in
  let args=List.init(Random.State.int random 9)(fun _->candidates.(Random.State.int random(Array.length candidates)))in
  check~mode:(index mod 6)~mutation:(index mod 9)operation name args
 done;
 Printf.printf"mutation byte grammar: %d comparisons; total ordered cases now %d\n%!"!grammar!checks

(* Raw public out-record and unused stdout-peer lifetime: the native oracle
   reads out.e inside each fold callback rather than preprojecting the field. *)
let raw_output_retention engine category args=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 4);
 Vfs.install"/file"(Vfs.new_file"old");
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let output,wakeup=Lwt.task()in let record=Weak.create 1 and peer=Weak.create 1 in
 let p=(fun()->
  let marker=Bytes.make(1024*1024)'p'in Weak.set peer 0(Some marker);
  let out={Shell.o=(fun _->ignore(Sys.opaque_identity marker);Lwt.return_unit);e=(fun _->output)}in
  Weak.set record 0(Some out);engine io out category "test" args)()in
 if not(Lwt.is_sleeping p)then failwith"raw output lifetime case did not reach pending report";
 Gc.full_major();Gc.full_major();let pending=Weak.check record 0,Weak.check peer 0 in
 Lwt.cancel p;Gc.full_major();Gc.full_major();let cancelled=Weak.check record 0,Weak.check peer 0 in
 ignore(Sys.opaque_identity p);ignore(Sys.opaque_identity wakeup);pending,cancelled
let ()=List.iter(fun(category,args)->
 let old=raw_output_retention Ocaml_shell_mutation_native_reference.run category args in
 let fresh=raw_output_retention Shell_mutation_bindings.run category args in
 if old<>fresh then failwith(Printf.sprintf"raw public output/peer retention mismatch old=%s new=%s"(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])));
 Printf.printf"mutation raw output lifetime: pending-record=%b pending-peer=%b cancelled-record=%b cancelled-peer=%b\n%!"(fst(fst fresh))(snd(fst fresh))(fst(snd fresh))(snd(snd fresh))
 )[Shell.Command.Builtin_mkdir,["file"];Shell.Command.Builtin_mkdir,["file";"next"];Shell.Command.Builtin_rm,["missing"];Shell.Command.Builtin_rm,["missing";"next"];Shell.Command.Builtin_touch,["missing/new"];Shell.Command.Builtin_touch,["missing/new";"next"]]

let raw_mutable_diagnostic engine=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 4);
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let path=Bytes.to_string(Bytes.of_string"missing")and name=Bytes.to_string(Bytes.of_string"rm")in
 let messages=Buffer.create 64 in
 let out={Shell.o=(fun _->assert false);e=(fun text->Buffer.add_string messages text;Lwt.return_unit)}in
 Shell_mutation_native_probe.parent_hook:=(fun actual->
  if actual!=path then failwith"rm copied path before parent";
  Bytes.set(Bytes.unsafe_of_string path)0 'X';Bytes.set(Bytes.unsafe_of_string name)0 'z';raise(Vfs.Err 2));
 let result=try Lwt_main.run(engine io out Shell.Command.Builtin_rm name [path])with error->Shell_mutation_native_probe.parent_hook:=(fun _->());raise error in
 Shell_mutation_native_probe.parent_hook:=(fun _->());result,Buffer.contents messages

let successful_large_remove engine path=
 let table=Hashtbl.create 1 in let node=ref 0 in
 let effects={A.lookup=(fun _->None);parent=(fun _->node,"child");absolute=(fun s->s);mkdir_p=(fun _->node);
  is_vfs_error=(function Vfs.Err _->true|_->false);entries=(fun _->table);member=(fun _ _->true);find=(fun _ _->node);
  kind=(fun _->P.Other);length=Hashtbl.length;remove=(fun _ _->());create_table=(fun _->table);make_node=(fun _ _->node);
  now=(fun()->0);mtime=(fun _ _->());add=(fun _ _ _->());write=(fun _ _->assert false);report=(fun _->failwith"successful rm constructed a diagnostic")}in
 let args=["--";path]in Gc.full_major();let before=Gc.allocated_bytes()in
 let p=engine effects P.Remove "rm" args in let allocated=Gc.allocated_bytes()-.before in
 if Lwt.state p<>Lwt.Return 0 then failwith"large successful rm did not finish";allocated
let ()=List.iter(fun size->let path=String.make size 'x'in
 let old=successful_large_remove O.run path in let fresh=successful_large_remove checked_run path in
 if fresh>old+.65536. then failwith(Printf.sprintf"successful rm eagerly copies diagnostic path size=%d old=%.0f source=%.0f"size old fresh);
 Printf.printf"mutation successful rm allocation: size=%d old=%.0f source=%.0f\n%!"size old fresh
 )[16*1024*1024;64*1024*1024]

let ()=
 let old=raw_mutable_diagnostic Ocaml_shell_mutation_native_reference.run in
 let fresh=raw_mutable_diagnostic Shell_mutation_bindings.run in
 if old<>fresh then failwith(Printf.sprintf"raw rm mutable diagnostic mismatch old=%s new=%s"(snd old)(snd fresh));
 if old<>(1,"zm: cannot remove 'Xissing': No such file or directory\n")then failwith"mutable diagnostic witness ineffective";
 Printf.printf"mutation raw mutable name/path diagnostic matches live original\n%!"

(* Consumed argv elements and unused command names must not be retained by a
   later fold iteration. The raw native oracle and actual bridge are both used. *)
let raw_consumed_path_retention engine category name_needed=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 4);
 let output,wakeup=Lwt.task()and weak_path=Weak.create 1 and weak_name=Weak.create 1 in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let out={Shell.o=(fun _->assert false);e=(fun _->output)}in
 let p=(fun()->
  let first=String.make(1024*1024)'x'in Weak.set weak_path 0(Some first);
  let name=Bytes.to_string(Bytes.of_string(if name_needed then"rm"else"unused-command"))in Weak.set weak_name 0(Some name);
  let node=Vfs.new_file"a"in
  (match category,Vfs.root.Vfs.kind with Shell.Command.Builtin_rm,Vfs.Dir h->Hashtbl.replace h first node|_->());
  (* First path succeeds without a pending callback; second parent alone fails. *)
  Shell_mutation_native_probe.parent_hook:=(fun path->if path="pending/fail"then raise(Vfs.Err 2));
  let result=engine io out category name ["--";first;"pending/fail"]in
  result)()in
 Shell_mutation_native_probe.parent_hook:=(fun _->());
 if not(Lwt.is_sleeping p)then failwith"consumed path case failed to wait";
 Gc.full_major();Gc.full_major();let pending=Weak.check weak_path 0,Weak.check weak_name 0 in
 Lwt.cancel p;Gc.full_major();Gc.full_major();let cancelled=Weak.check weak_path 0,Weak.check weak_name 0 in
 ignore(Sys.opaque_identity p);ignore(Sys.opaque_identity wakeup);pending,cancelled
let ()=List.iter(fun(category,needed)->
 let old=raw_consumed_path_retention Ocaml_shell_mutation_native_reference.run category needed in
 let fresh=raw_consumed_path_retention Shell_mutation_bindings.run category needed in
 if old<>fresh then failwith(Printf.sprintf"raw consumed argv/name lifetime mismatch old=%s new=%s"(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])));
 if fst(fst fresh)then failwith"consumed argv witness still has a namespace key owner";
 Printf.printf"mutation consumed path/name lifetime: pending-path=%b pending-name=%b cancelled-path=%b cancelled-name=%b\n%!"(fst(fst fresh))(snd(fst fresh))(fst(snd fresh))(snd(snd fresh))
 )[Shell.Command.Builtin_rm,true;Shell.Command.Builtin_mkdir,false;Shell.Command.Builtin_touch,false]

let static_mkdir_message engine=
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let messages=ref[]in let out={Shell.o=(fun _->assert false);e=(fun text->messages:=text::!messages;Lwt.return_unit)}in
 ignore(Lwt_main.run(engine io out Shell.Command.Builtin_mkdir "mkdir" []));
 let first=List.hd !messages in let byte=first.[0]in
 Bytes.set(Bytes.unsafe_of_string first)0 'Q';
 let outcome=try
  ignore(Lwt_main.run(engine io out Shell.Command.Builtin_mkdir "mkdir" []));
  let second=List.hd !messages in first==second,second.[0]
 with error->Bytes.set(Bytes.unsafe_of_string first)0 byte;raise error in
 Bytes.set(Bytes.unsafe_of_string first)0 byte;outcome
let ()=
 let old=static_mkdir_message Ocaml_shell_mutation_native_reference.run and fresh=static_mkdir_message Shell_mutation_bindings.run in
 if old<>fresh || old<>(true,'Q')then failwith(Printf.sprintf"static mkdir diagnostic sharing mismatch old=%b/%c source=%b/%c"(fst old)(snd old)(fst fresh)(snd fresh));
 Printf.printf"mutation static mkdir diagnostic: repeated identity and unsafe mutation preserved\n%!"
