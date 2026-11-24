module P=Find_traversal
module A=Find_traversal_adapter
module R=Ocaml_find_traversal_reference
module F=Find_traversal_factory
type implementation=Original|Frozen|Source
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let error=function R.Quit->"Quit"|Vfs.Err n->"Vfs.Err:"^string_of_int n|e->Printexc.to_string e
let graph()=
 let make ino kind={Vfs.ino;kind;mode=0o755;mtime=0.;nlink=1}in
 let dir ino=make ino(Vfs.Dir(Hashtbl.create 10))in
 let root=dir 1 and sub=dir 3 and twin=dir 1 in
 let file=make 2(Vfs.File{data=Vfs.Disk{off=0;size=1}})in
 let link=make 4(Vfs.Symlink"file")and broken=make 5(Vfs.Symlink"broken")and rootlink=make 6(Vfs.Symlink"root")in
 let put dir name node=Hashtbl.add(Vfs.entries dir)name node in
 put root "a" file;put root "dir" sub;put root "link" link;put root "broken" broken;put root "twin" twin;
 put sub "loop" root;put sub "z" file;put twin "inside" file;put twin "parent" root;
 let nodes=["root",root;"sub",sub;"twin",twin;"file",file;"link",link;"broken",broken;"rootlink",rootlink]in
 let label node=match List.find_opt(fun(_,n)->n==node)nodes with Some(name,_)->name|_->"unknown"in
 let resolve follow path=
  let rec walk node parts=match parts with
   |[]->if follow then match node.Vfs.kind with Vfs.Symlink"file"->file|Vfs.Symlink"root"->root|Vfs.Symlink _->raise(Vfs.Err Vfs.enoent)|_->node else node
   |name::rest->match node.Vfs.kind with Vfs.Dir entries->(match Hashtbl.find_opt entries name with Some child->walk child rest|None->raise(Vfs.Err Vfs.enoent))|_->raise(Vfs.Err Vfs.enotdir)in
  match String.split_on_char '/' path with
  |"root"::parts->walk root parts|["link-root"]->walk rootlink []|"second"::parts->walk sub parts|_->raise(Vfs.Err Vfs.enoent)in
 root,sub,twin,nodes,label,resolve
let scenario ?fault ?(fault_errno=false) ?(cancel=false) ?cancel_after ?bounds seed callback_mode paths=
 let run implementation=
  let root,sub,twin,nodes,label,resolve=graph()in
  let follow=ref(seed land 1<>0)and depth_first=ref(seed land 2<>0)in
  let maximum,minimum=match bounds with Some(maximum,minimum)->maximum,minimum|None->(if seed land 4<>0 then Some 2 else None),(if seed land 8<>0 then 1 else 0)in
  let maxdepth=ref maximum and mindepth=ref minimum in
  let status=ref 0 and trace=ref[]and pending=Queue.create()and count=ref 0 and remaining=ref fault in
  let record event=trace:=event::!trace;match !remaining with
   |Some 0->if fault_errno then raise(Vfs.Err Vfs.enoent)else failwith"injected traversal primitive fault"
   |Some n->remaining:=Some(n-1)|None->()in
  let native_resolve follow path=record(Printf.sprintf"resolve:%b:%s"follow path);resolve follow path in
  let native_children node=record("children:"^label node);Cmd.sorted_entries node in
  let native_seen node seen=record("seen:"^label node^":"^String.concat","(List.map label seen));List.memq node seen in
  let native_join a b=record("join:"^a^":"^b);Cmd.join a b in
  R.resolver:=native_resolve;R.children:=native_children;R.seen:=native_seen;R.joiner:=native_join;
  let mutate display prune=
   if seed land 16<>0&&display="root/dir"then prune();
   if seed land 32<>0 then begin
    if !count=1 then (depth_first:=not !depth_first;follow:=not !follow;mindepth:=1);
    if !count=2 then(maxdepth:=Some 1;prune())
   end;
   if seed land 64<>0&& !count=1 then Hashtbl.remove(Vfs.entries root)"broken"in
  let callback name value=
   incr count;record(Printf.sprintf"%s:%d:status=%d"name !count !status);
   let selected=(!count+seed)mod 4=0 in
   if not selected then Lwt.return value else
   match callback_mode with
   |0->Lwt.return value|1->raise(Failure"synchronous callback fault")
   |2->Lwt.fail(Failure"rejected callback")|3->Lwt.fail R.Quit
   |mode->let promise,wake=Lwt.task()in
    Queue.add((fun()->if mode=5 then Lwt.wakeup_exn wake(Failure"delayed callback fault")
     else if mode=6 then Lwt.wakeup_exn wake R.Quit
     else if mode=7 then Lwt.wakeup_exn wake Lwt.Canceled else Lwt.wakeup wake value))pending;promise in
  let evaluate display node lnode depth prune=
   record(Printf.sprintf"entry:%s:%s:%s:%d"display(label node)(label lnode)depth);
   mutate display prune;callback "evaluate" false in
  let evaluate_frozen (entry:Find_format_adapter.entry)=
   evaluate entry.display entry.node entry.lnode entry.depth (fun()->entry.pruned<-true) in
  let evaluate_source (entry:Findx.entry)=
   evaluate entry.display entry.node entry.lnode entry.depth (fun()->entry.pruned<-true) in
  let flush()=callback "flush"()in
  let report message=record("report:"^message);callback "error"()in
  let set_failed()=status:=1 in
  let native={(A.intrinsics ~cwd:"/" ~follow ~maxdepth ~mindepth ~depth_first ~is_quit:(function R.Quit->true|_->false))with
   P.native_try_resolve=(fun follow path->try Some(native_resolve follow path)with Vfs.Err _->None);
   native_resolve=native_resolve true;native_children;native_seen;native_join}in
  let made=try Some(match implementation with
    |Original->R.run ~follow ~maxdepth ~mindepth ~depth_first ~eval:evaluate_frozen ~flush_out:flush ~status {R.cwd="/";err=report} paths
    |Frozen->A.run_with native ~evaluate:evaluate_source ~flush ~report ~set_failed(P.Traverse paths)
    |Source->P.run_with native evaluate_source flush report set_failed (P.Traverse paths)),None
   with e->None,Some(error e)in
  let phase()=match made with Some promise,_->(match Lwt.state promise with Lwt.Return()->`Return|Lwt.Fail e->`Failed(error e)|Lwt.Sleep->`Pending)
   |_,Some e->`Thrown e|_->assert false in
  let state()= !status,!follow,!depth_first,!maxdepth,!mindepth,List.map(fun(name,node)->name,node.Vfs.mode,List.map fst(Cmd.sorted_entries node))nodes in
  let observations=ref[("initial",phase(),state(),List.rev !trace)]in
  let cancel_now label=
   let scope=try(match made with Some promise,_->Lwt.cancel promise|_->());label^" cancel returned"with e->label^" cancel threw:"^error e in
   observations:=(scope,phase(),state(),List.rev !trace)::!observations in
  if cancel then cancel_now "initial";
  let wakes=ref 0 in
  while not(Queue.is_empty pending)do
   let wake=Queue.take pending in
   let scope=try wake();"wake returned"with e->"wake threw:"^error e in
   observations:=(scope,phase(),state(),List.rev !trace)::!observations;
   incr wakes;if cancel_after=Some !wakes then cancel_now "resumed"
  done;
  List.rev !observations,List.length !trace in
 let expected,count=run Original and frozen,_=run Frozen and actual,_=run Source in
 check(Printf.sprintf"walk seed=%d mode=%d cancel=%b fault=%s"seed callback_mode cancel(match fault with None->"none"|Some n->string_of_int n))(expected,expected) (frozen,actual);
 count
let ()=
 let paths=["root";"missing";"link-root";"second"]in
 for seed=0 to 127 do
  for mode=0 to 7 do
   ignore(scenario seed mode paths);
   if mode>=4 then ignore(scenario ~cancel:true seed mode paths)
  done
 done;
 List.iter(fun seed->List.iter(fun mode->let count=scenario seed mode paths in
  for fault=0 to count-1 do
   ignore(scenario ~fault seed mode paths);ignore(scenario ~fault ~fault_errno:true seed mode paths)
  done)[0;1;2;3;4;5;6;7])[0;1;2;3;16;32;64;127];
 List.iter(fun minimum->List.iter(fun maximum->List.iter(fun seed->
  ignore(scenario ~bounds:(maximum,minimum) seed 0 paths);
  ignore(scenario ~bounds:(maximum,minimum) seed 4 paths)) [0;1;2;3;32;64])
  [None;Some min_int;Some(-1);Some 0;Some 1;Some 2;Some max_int])
  [min_int;-1;0;1;2;max_int];
 for seed=0 to 127 do List.iter(fun mode->List.iter(fun index->
  ignore(scenario ~cancel_after:index seed mode paths))[1;2;3])[4;5;6;7]done;
 List.iter(fun paths->ignore(scenario 0 0 paths);ignore(scenario 1 4 paths))
  [[];["missing"];["link-root"];["root/broken"];["root/link"];["root/twin"];["root/dir/loop"]];
 Printf.printf"Find traversal: %d ordered VFS/entry/state/async-scope/cancellation and fault-prefix comparisons passed\n"!checks

let scope=Lwt.new_key ()
exception Traversal_fault of string
let flags ()=ref false,ref None,ref 0,ref false

let real_factory source cancel =
 let follow,maxdepth,mindepth,depth_first=flags () in
 let status=ref 0 and events=ref [] in
 let directory=Vfs.mkdir_p "/traversal-test" in
 Hashtbl.reset (Vfs.entries directory);
 let file=Vfs.new_file "child" and link=Vfs.mk (Vfs.Symlink "a") 0o777 in
 Vfs.add directory "a" file;
 Vfs.add directory "b" link;
 let raw,wake=Lwt.task () in
 let record stage=events:=(stage,Lwt.get scope,!status):: !events in
 let evaluate (entry:Findx.entry) =
  let current=entry.display in
  record ("eval:"^current);
  (match entry.rel with
   | "" ->
     if entry.node!=directory || entry.lnode!=directory || entry.depth<>0 then
      failwith "find changed the starting entry aliases";
     follow:=true
   | "a" ->
     if entry.node!=file || entry.lnode!=file || entry.depth<>1 then failwith "find changed the regular entry aliases"
   | "b" ->
     if entry.node!=file || entry.lnode!=link || entry.depth<>1 then failwith "find changed followed vs raw entry aliases"
   | _ -> failwith "unexpected relative path");
  Lwt.return_true in
 let flushed=ref false in
 let flush ()=
  record "flush";
  if not !flushed then (flushed:=true;raw) else Lwt.return_unit in
 let report message=record message;Lwt.return_unit in
 let paths=["missing";"../traversal-test"] in
 let is_quit=function R.Quit->true|_->false in
 let pending=Lwt.with_value scope (Some 29) (fun ()->
  if source then F.traverse "/traversal-test" follow maxdepth mindepth depth_first is_quit
      evaluate flush report status paths
  else A.traverse ~cwd:"/traversal-test" ~follow ~maxdepth ~mindepth ~depth_first ~is_quit
      ~evaluate ~flush ~report ~status paths) in
 let phase value=match Lwt.state value with
  | Lwt.Sleep->"pending"|Lwt.Return ()->"ready"
  | Lwt.Fail Lwt.Canceled->"cancelled"|Lwt.Fail e->"fault:"^error e in
 let before=phase pending,phase raw,List.rev !events in
 if before<>("pending","pending",["flush",Some 29,1]) then failwith "find changed status/flush construction phase";
 if cancel then Lwt.cancel pending else Lwt.with_value scope (Some 41) (fun ()->Lwt.wakeup wake ());
 before,(phase pending,phase raw,List.rev !events)

let run_with source native evaluate flush report action =
 let set_failed ()=() in
 if source then P.run_with native evaluate flush report set_failed action
 else A.run_with native ~evaluate ~flush ~report ~set_failed action

let () =
 List.iter (fun cancel->check "real factory entry fields and raw output scope"
  (real_factory false cancel) (real_factory true cancel)) [false;true];
 let follow,maxdepth,mindepth,depth_first=flags () in
 let native=A.intrinsics ~cwd:"/" ~follow ~maxdepth ~mindepth ~depth_first ~is_quit:(fun _->false) in
 let unused _=assert false in
 let raw,_=Lwt.task () in
 let reason=Traversal_fault(Sys.opaque_identity "provider") in
 let observe source mode =
  let pending,wake=Lwt.task () in
  let called=ref [] in
  let flush ()=
   called:=Lwt.get scope:: !called;
   if mode=0 then raise reason else if mode=1 then Lwt.fail reason else pending in
  let run ()=run_with source native unused flush unused (P.Sequence(P.Flush,fun ()->P.Done)) in
  let result=try `Promise(Lwt.with_value scope(Some 67)run)
   with raised when raised==reason->`Throw in
  let phase ()=match result with `Throw->"throw"| `Promise p->
   match Lwt.state p with Lwt.Sleep->"pending"|Lwt.Return ()->"ready"
    |Lwt.Fail raised when raised==reason->"reject"|Lwt.Fail _->failwith "find replaced physical exception" in
  let before=phase () in
  if mode=2 then Lwt.with_value scope(Some 79)(fun ()->Lwt.wakeup_exn wake reason);
  before,phase (),List.rev !called in
 List.iter(fun mode->check "exact synchronous/bind/wakeup exception boundaries"
  (observe false mode)(observe true mode))[0;1;2];
 List.iter (fun source->
  if run_with source native unused (fun ()->raw) unused P.Flush!=raw then
   failwith "find flush did not return the borrowed raw promise";
  if run_with source native unused unused (fun _->raw) (P.Report "borrowed")!=raw then
   failwith "find report did not return the borrowed raw promise")
 [false;true];
 Printf.printf "Find traversal: real native-entry aliases, live flags, exact fault phases and raw promise identities passed\n%!"

let[@inline never] evaluated_entry source =
 let slot=Weak.create 1 in
 let follow,maxdepth,mindepth,depth_first=flags () in
 let native=A.intrinsics ~cwd:"/" ~follow ~maxdepth ~mindepth ~depth_first ~is_quit:(fun _->false) in
 let node=Vfs.mk (Vfs.Chr "probe") 0o600 in
 let[@inline never] entry () =
  let value={Findx.start="probe";display="probe";rel="";node;lnode=node;depth=0;pruned=false} in
  Weak.set slot 0 (Some value);value in
 let raw,wake=Lwt.task () in
 let during=ref None in
 let collect ()=Gc.full_major ();Gc.full_major ();Weak.check slot 0 in
 let evaluate value =
  if (match Weak.get slot 0 with Some expected->value!=expected|_->true) then
   failwith "find copied evaluation entry";
  during:=Some (collect (),Lwt.get scope);raw in
 let unused _=assert false in
 let pending=Lwt.with_value scope (Some 43) (fun ()->
  run_with source native evaluate unused unused (P.Check (entry ()))) in
 let when_pending=collect () in
 if not (Lwt.is_sleeping pending) then failwith "find evaluation is not pending";
 Lwt.wakeup wake true;
 !during,when_pending,collect (),Lwt.is_sleeping raw
let () =
 check "evaluation borrowed entry lifetime or scope changed"
  (evaluated_entry false) (evaluated_entry true);
 Printf.printf "Find traversal: %d cases including pending evaluation-entry Weak windows passed\n%!" !checks

let () =
 let follow,maxdepth,mindepth,depth_first=flags () in
 let base=A.intrinsics ~cwd:"/" ~follow ~maxdepth ~mindepth ~depth_first ~is_quit:(fun _->false) in
 let node=Vfs.mk (Vfs.Chr "leaf") 0o600 in
 let count=100001 in
 let paths=List.init count (fun _->"leaf") in
 let native={base with P.native_try_resolve=(fun _ _->Some node)} in
 let measure source =
  let evaluated=ref 0 and flushed=ref 0 in
  let evaluate (entry:Findx.entry) =
   if entry.node!=node || entry.lnode!=node then failwith "large traversal copied its leaf";
   incr evaluated;Lwt.return_true in
  let flush ()=incr flushed;Lwt.return_unit in
  Gc.full_major ();
  let before=Gc.allocated_bytes () in
  let result=run_with source native evaluate flush (fun _->assert false) (P.Roots paths) in
  let bytes=Gc.allocated_bytes () -. before in
  if Lwt.state result<>Lwt.Return () || !evaluated<>count || !flushed<>count then
   failwith "large ordered traversal changed the synchronous fold";
  bytes in
 let frozen=measure false and source=measure true in
 incr checks;
 Printf.printf "Find traversal: %d synchronous roots, frozen %.0f B, Source %.0f B (%d total comparisons)\n%!"
  count frozen source !checks
