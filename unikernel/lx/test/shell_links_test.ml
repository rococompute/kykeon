module Native_vfs=Vfs
module O=Ocaml_shell_links_reference
module A=Shell_links_adapter
open O
let checked=ref 0
let error_text=function Harness_failure _ as error->raise error|error->Printexc.to_string error
let phase promise=match Lwt.state promise with Lwt.Return n->`Return n|Lwt.Fail error->`Fail(error_text error)|Lwt.Sleep->`Pending
let ensure label result=incr checked;if not result then failwith label
let effects io fail recurse={A.parse=O.opt_flags;length=O.List.length;lookup=(fun path->O.Vfs.lookup~cwd:io.state.State.state_cwd path);
 directory=(fun node->match node.kind with Dir _->true|_->false);has=O.has;basename=O.Filename.basename;join=O.Cmd.join;
 parent=(fun path->O.Vfs.parent~cwd:io.state.State.state_cwd path);exists=(fun dir name->O.Hashtbl.mem(O.Vfs.entries dir)name);
 symlink=(fun target mode->O.Vfs.mk(Symlink target)mode);resolve=(fun path->fst(O.Vfs.resolve~cwd:io.state.State.state_cwd path));
 increment=(fun node->node.nlink<-node.nlink+1);add=O.Vfs.add;fail;recurse}
let capture original args directory exists target_exists nlink mode mutation fail_at native_error=
 O.events:=[];O.ordinal:=0;O.fail_at:=None;O.error:=native_error;O.hook:=(fun _->());O.serial:=100;
 O.Hashtbl.clear O.Vfs.nodes;
 let dir={id=1;kind=Dir(Hashtbl.create 8);nlink=1;mode=0o755}and target={id=2;kind=File;nlink;mode=0o644}
 and link={id=3;kind=File;nlink=7;mode=0o777}in
 O.Vfs.root:=Some dir;
 if directory then Hashtbl.replace O.Vfs.nodes "link" dir;
 if target_exists then Hashtbl.replace O.Vfs.nodes "target" target;
 if exists then(match dir.kind with Dir table->Hashtbl.replace table"link"link;Hashtbl.replace table"target"link|_->());
 let io={state={State.state_cwd="/first"}}in
 O.hook:=(fun name->match mutation,name with
 |1,"lookup"->dir.kind<-File
 |2,"parent"->io.state<-{State.state_cwd="/later"}
 |3,"resolve"->target.nlink<-max_int
 |4,"add"->target.nlink<-min_int
 |5,"entries"->dir.kind<-File
 |_->());
 let gate,wake=Lwt.task()in
 let deliver code=match mode with 0->Lwt.return code|1->Lwt.fail(Failure"rejected")|2->raise(Failure"thrown")|_->gate in
 let write text=emit "stderr"[text];Lwt.map(fun _->())(deliver 1)in
 O.fail_write:=write;O.recurse:=(fun _->deliver 29);
 let fail text=write text|>Lwt.map(fun()->1)in
 let recurse args=O.command io("ln"::args@["."])~stdin:(fun()->Lwt.return "")()in
 O.events:=[];O.ordinal:=0;O.fail_at:=fail_at;
 let observed=Lwt.with_value O.scope(Some"caller")(fun()->try `Promise(if original then O.run io args (fun()->Lwt.return "")()else A.run(effects io fail recurse)args)with Harness_failure _ as error->raise error|error->`Throw(error_text error))in
 let initial=match observed with `Throw error->`Throw error|`Promise promise->phase promise in
 let raw=match observed with `Promise promise->promise==gate|_->false in
 if Lwt.is_sleeping gate then Lwt.with_value O.scope(Some"resolver")(fun()->Lwt.wakeup wake 31);
 let final=match observed with `Throw error->`Throw error|`Promise promise->phase promise in
 O.fail_at:=None;O.hook:=(fun _->());
 let entries=match dir.kind with Dir table->Hashtbl.fold(fun key node acc->(key,node.id,node.nlink,node.mode,(match node.kind with Symlink text->Some text|_->None))::acc)table[]|>List.sort compare|_->[]in
 initial,final,raw,List.rev !(O.events),target.nlink,entries,io.state
let check args directory exists target_exists nlink mode mutation fail_at native_error=
 let old=capture true args directory exists target_exists nlink mode mutation fail_at native_error
 and fresh=capture false args directory exists target_exists nlink mode mutation fail_at native_error in
 incr checked;if old<>fresh then failwith(Printf.sprintf"ln#%d args=%s mode%d mutation%d fault%s" !checked(String.concat","args)mode mutation(Option.fold~none:"none"~some:string_of_int fail_at));old
let ()=
 let cases=[[];["target"];["target";"link"];["target";"link";"extra"];["target";"link";"x";"y"];["-s";"target";"link"];["-f";"target";"link"];["-sf";"target";"link"];["-n";"target";"link"];["-T";"target";"link"];["-sfnT";"target";"link"];["--";"target";"link"];["-s";"target"];["a/b";"link"]]in
 List.iter(fun args->List.iter(fun directory->List.iter(fun exists->List.iter(fun target_exists->List.iter(fun nlink->for mode=0 to 3 do for mutation=0 to 5 do
 ignore(check args directory exists target_exists nlink mode mutation None(Failure"fault"))
 done done)[min_int;-1;0;1;max_int])[false;true])[false;true])[false;true])cases;
 List.iter(fun args->for mutation=0 to 5 do
 let _,_,_,events,_,_,_=check args true true true 1 0 mutation None(Failure"fault")in
 List.iteri(fun n _->ignore(check args true true true 1 0 mutation(Some n)(Vfs.Err 42));ignore(check args true true true 1 0 mutation(Some n)(Failure"unknown")))events
 done)cases;
 Printf.printf"PASS: %d ln grammar/path/order/mutation/fault/native-promise comparisons\n%!" !checked
let ()=
 let stdin()=Lwt.return ""in
 let io=Shell.make_io~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let directory=Native_vfs.mk(Native_vfs.Dir(Hashtbl.create 8))0o755 in
 Native_vfs.add Native_vfs.root "ln-fixture" directory;
 let target=Native_vfs.mk(Native_vfs.File{data=Native_vfs.Mem{b=Bytes.of_string"contents";size=8}})0o644 in
 Native_vfs.add directory "target" target;
 let stderr=Buffer.create 32 in let out={Shell.o=(fun _->Lwt.return_unit);e=(fun text->Buffer.add_string stderr text;Lwt.return_unit)}in
 let hard=Shell.command io["ln";"/ln-fixture/target";"/ln-fixture/hard"]~stdin out in
 ensure"actual hardlink node identity/count"(phase hard=`Return 0&&target.Native_vfs.nlink=2&&fst(Native_vfs.resolve~cwd:"/""/ln-fixture/hard")==target);
 let symbolic=Shell.command io["ln";"-s";"target";"/ln-fixture/symbolic"]~stdin out in
 let created=fst(Native_vfs.resolve~follow:false~cwd:"/""/ln-fixture/symbolic")in
 ensure"actual symlink target/mode"(phase symbolic=`Return 0&&created.Native_vfs.mode=0o777&&created.kind=Native_vfs.Symlink"target");
 let missing=Shell.command io["ln";"a";"b";"c"]~stdin out in
 ensure"actual legacy three-operand rejection"(phase missing=`Return 1&&Buffer.contents stderr="ln: missing file operand\n")
let[@inline never] pending_provider original recursive=
 O.events:=[];O.ordinal:=0;O.fail_at:=None;O.hook:=(fun _->());
 let marker=Bytes.make(1024*1024)'p'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let io={state={State.state_cwd="/"}}in let gate,wake=Lwt.task()in
 let observe()=if Bytes.length(Sys.opaque_identity marker)<>1024*1024 then raise(Harness_failure"provider marker")in
 let write _=observe();Lwt.map(fun _->())gate in
 O.fail_write:=write;O.recurse:=(fun _->observe();gate);
 let fail text=Lwt.map(fun()->1)(write text)in
 let recurse args=O.command io("ln"::args@["."])~stdin:(fun()->Lwt.return"")()in
 let args=if recursive then["target"]else[]in
 let result=if original then O.run io args(fun()->Lwt.return"")()else A.run(effects io fail recurse)args in
 O.events:=[];O.fail_write:=(fun _->Lwt.return_unit);O.recurse:=(fun _->Lwt.return 29);weak,result,gate,wake
let ()=
 List.iter(fun recursive->
  let old,op,og,ow=pending_provider true recursive and fresh,np,ng,nw=pending_provider false recursive in
  Gc.full_major();Gc.full_major();
  ensure"ln pending terminal retained consumed provider"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
  if recursive then ensure"ln recursive command raw promise identity"(op==og&&np==ng);
  Lwt.wakeup ow 31;Lwt.wakeup nw 31;
  ensure"ln terminal completion changed"(phase op=phase np)
 )[false;true];
 (* Unknown driver faults must escape the harness rather than compare equal. *)
 let escaped=try ignore(check[]false false false 1 0 0(Some 0)(Harness_failure"guard"));false with Harness_failure"guard"->true in
 ensure"ln harness driver error was compared"escaped;
 let _,_,raw,_,_,_,_=check["target"]false false true 1 3 0 None(Failure"unused")in
 ensure"ln single operand wrapping lost raw recursion"raw;
 Printf.printf"PASS: %d final ln checks including actual production nodes,raw recursive promises and Weak providers\n%!" !checked
let real_io()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()
let[@inline never] actual_pending original=
 let marker=Bytes.make(1024*1024)'o'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let gate,wake=Lwt.task()in
 let out={Shell.o=(fun _->if Bytes.length(Sys.opaque_identity marker)=0 then assert false;Lwt.return_unit);e=(fun _->gate)}in
 let io=real_io()in
 let promise=if original then Ocaml_shell_links_production_reference.run io[]~stdin:(fun()->Lwt.return"")out
 else Shell.command io["ln"]~stdin:(fun()->Lwt.return"")out in
 weak,promise,wake
let ()=
 let old,op,ow=actual_pending true and fresh,np,nw=actual_pending false in
 Gc.full_major();Gc.full_major();
 ensure"actual ln raw pending stdout-record lifetime changed"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
 Lwt.wakeup ow();Lwt.wakeup nw();ensure"actual raw ln error mapping changed"(phase op=`Return 1&&phase np=`Return 1);
 let text=String.make(1024*1024)'x'in
 let measure original=
  let path=if original then"/ln-fixture/long-native"else"/ln-fixture/long-source"in
  let io=real_io()and out={Shell.o=(fun _->Lwt.return_unit);e=(fun _->raise(Harness_failure"long link unexpectedly failed"))}in
  Gc.full_major();let before=Gc.allocated_bytes()and start=Sys.time()in
  let promise=if original then Ocaml_shell_links_production_reference.run io["-s";text;path]~stdin:(fun()->Lwt.return"")out
  else Shell.command io["ln";"-s";text;path]~stdin:(fun()->Lwt.return"")out in
  let bytes=Gc.allocated_bytes()-.before in
  let created=fst(Native_vfs.resolve~follow:false~cwd:"/"path)in
  ensure"large symlink target content/identity changed"(phase promise=`Return 0&&match created.Native_vfs.kind with Native_vfs.Symlink saved->saved==text|_->false);
  Printf.printf"Ln %s1MiB target incl inherited opt_flags: %.0fB,%.6fs\n%!"(if original then"raw-native"else"Source")bytes(Sys.time()-.start);bytes in
 let old=measure true and fresh=measure false in
 ensure"ln introduced target-sized allocation"(fresh<=old+.16384.);
 Printf.printf"PASS: %d ln final checks including raw actual output-record Weak/GC and1MiB alias/allocation\n%!" !checked
