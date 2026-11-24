module Native_vfs=Vfs
module O=Ocaml_shell_links_reference
module A=Shell_links_adapter
module P=Shell_links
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
let native_effects (original : ('n,'f) A.operations) : ('n,'f) P.operations = {
 P.parse=original.parse;length=original.length;lookup=original.lookup;
 directory=original.directory;has=original.has;basename=original.basename;join=original.join;
 parent=original.parent;has_entry=original.exists;symlink=original.symlink;
 resolve=original.resolve;increment=original.increment;add=original.add;
 fail=original.fail;recurse=original.recurse
}
type implementation = Original | Frozen | Generated
let capture implementation args directory exists target_exists nlink mode mutation fail_at native_error=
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
 let observed=Lwt.with_value O.scope(Some"caller")(fun()->try `Promise(
  match implementation with
  | Original -> O.run io args (fun()->Lwt.return "")()
  | Frozen -> A.run (effects io fail recurse) args
  | Generated -> P.run (native_effects(effects io fail recurse)) args)
  with Harness_failure _ as error->raise error|error->`Throw(error_text error))in
 let initial=match observed with `Throw error->`Throw error|`Promise promise->phase promise in
 let raw=match observed with `Promise promise->promise==gate|_->false in
 if Lwt.is_sleeping gate then Lwt.with_value O.scope(Some"resolver")(fun()->Lwt.wakeup wake 31);
 let final=match observed with `Throw error->`Throw error|`Promise promise->phase promise in
 O.fail_at:=None;O.hook:=(fun _->());
 let entries=match dir.kind with Dir table->Hashtbl.fold(fun key node acc->(key,node.id,node.nlink,node.mode,(match node.kind with Symlink text->Some text|_->None))::acc)table[]|>List.sort compare|_->[]in
 initial,final,raw,List.rev !(O.events),target.nlink,entries,io.state
let check args directory exists target_exists nlink mode mutation fail_at native_error=
 let old=capture Original args directory exists target_exists nlink mode mutation fail_at native_error in
 let frozen=capture Frozen args directory exists target_exists nlink mode mutation fail_at native_error in
 let fresh=capture Generated args directory exists target_exists nlink mode mutation fail_at native_error in
 ensure "ln byte-exact frozen adapter trace" (old=frozen);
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
 let result=if original then O.run io args(fun()->Lwt.return"")()
 else P.run(native_effects(effects io fail recurse))args in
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

let ()=
 let node={id=92;kind=File;nlink=1;mode=0o600} in
 let name=Bytes.to_string(Bytes.of_string "borrowed name") in
 let path=Bytes.to_string(Bytes.of_string "borrowed path") in
 let pair=Sys.opaque_identity(node,name) in
 let args=[path;name] in
 let gate,_=Lwt.task() in
 let error=Vfs.Err 71 in
 let unused _=raise(Harness_failure"unexpected link provider") in
 let base={
  (effects {state={State.state_cwd="/links"}} unused unused) with
  A.parent=(fun provided->ensure"ln parent borrows pathname"(provided==path);pair);
  resolve=(fun provided->ensure"ln resolve borrows pathname"(provided==path);node);
  recurse=(fun provided->ensure"ln recurse borrows whole argv spine"(provided==args);gate)
 } in
 let cases=[A.perform; (fun e action->P.perform(native_effects e)action)] in
 List.iter(fun run->
  let parent=P.Parent(path,(function
   |Some result->ensure"ln success preserves provider pair"(result==pair);P.Done
   |None->raise(Harness_failure"unexpected parent failure")))in
  ensure"ln borrowed parent result"(phase(run base parent)=`Return 0);
  ensure"ln immediate raw recurse identity"(run base(P.Recurse args)==gate);
  let exact_exception thunk=
   let matched=try ignore(thunk());false with got when got==error->true in
   ensure"ln raw Vfs exception escaped at exact continuation stage"matched in
  exact_exception(fun()->run base(P.Parent(path,fun _->raise error)));
  exact_exception(fun()->run base(P.Resolve(path,fun _->raise error)));
  exact_exception(fun()->run {base with A.increment=(fun _->raise error)}
   (P.Resolve(path,fun _->P.Increment(node,P.Done))));
  exact_exception(fun()->run {base with A.add=(fun _ _ _->raise error)}
   (P.Parent(path,fun _->P.Add(node,name,node,P.Done))));
  let recovers operation=
   ensure"ln sibling provider Vfs failure is caught"
    (phase(run {base with A.parent=(fun _->raise error);resolve=(fun _->raise error)} operation)=`Return 0)in
  recovers(P.Parent(path,(function None->P.Done|Some _->raise(Harness_failure"parent Err was not caught"))));
  recovers(P.Resolve(path,(function None->P.Done|Some _->raise(Harness_failure"resolve Err was not caught"))))
 )cases;
 Printf.printf"PASS: %d ln checks including exact exceptions and borrowed pair/path/list handles\n%!" !checked

let[@inline never] terminal_scope run =
 let slot=Weak.create 1 and observed=ref None in
 let terminal _=
  Gc.full_major();Gc.full_major();
  observed:=Some(Weak.check slot 0);
  Lwt.return 1 in
 let[@inline never] invoke()=
  let owner=Bytes.make(1024*1024)'o' in
  Weak.set slot 0(Some owner);
  let unused _=raise(Harness_failure"unexpected terminal provider") in
  let ops={(effects {state={State.state_cwd="/"}} terminal terminal)with
   A.parse=(fun _->ignore(Sys.opaque_identity owner);unused ())}in
  run ops(P.Fail "terminal")in
 let result=invoke()in
 !observed,phase result
let ()=
 let old=terminal_scope A.perform in
 let fresh=terminal_scope(fun ops action->P.perform(native_effects ops)action)in
 Printf.printf"Ln raw terminal sibling Weak phase frozen=%s generated=%s\n%!"
  (match fst old with None->"unset"|Some live->string_of_bool live)
  (match fst fresh with None->"unset"|Some live->string_of_bool live);
 ensure"ln terminal sibling provider lifetime differs" (old=fresh&&old=(Some false,`Return 1))
