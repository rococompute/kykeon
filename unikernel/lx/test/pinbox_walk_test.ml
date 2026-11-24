open Lwt.Infix
module O=Ocaml_pinbox_walk_reference
module P=Pinbox_walk
module A=Pinbox_walk_adapter
let checked=ref 0
let show=function O.Failed message|Pinbox.Failed message->"failed:"^message|O.Primitive_fault m->"fault:"^m|exn->Printexc.to_string exn
let snapshot()=
 let rec scan path node=let info=path,node.Vfs.mode in match node.kind with
 |Vfs.Dir entries->(info,`Directory)::List.concat_map(fun(name,node)->scan(path^"/"^name)node)(List.sort compare(Hashtbl.fold(fun k v acc->(k,v)::acc)entries[]))
 |Vfs.File _->[(info,`Data(Lwt_main.run(Vfs.read_string node)))]
 |Vfs.Symlink target->[(info,`Link target)]|_->[(info,`Other)]in scan ""Vfs.root
let setup ?(wide=0) ?(depth=0) ?(links=false)()=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=1;Hashtbl.reset(Vfs.entries Vfs.root);
 List.iter(fun path->ignore(Vfs.mkdir_p path))["/work/root/.git";"/work/root/.jj";"/work/root/nested/.git";"/work/empty"];
 List.iter(fun(path,data)->Vfs.install path(Vfs.new_file ~mode:0o644 data))
 ["/work/root/a","first";"/work/root/z","last";"/work/root/.git/hidden","skip";"/work/root/.jj/hidden","skip";"/work/root/nested/.git/kept","keep"];
 for i=1 to wide do Vfs.install("/work/root/f"^string_of_int i)(Vfs.new_file "wide")done;
 if depth>0 then begin let directory="/deep/"^String.concat "/"(List.init depth(fun _->"d"))in ignore(Vfs.mkdir_p directory);Vfs.install(directory^"/leaf")(Vfs.new_file "deep")end;
 if links then Vfs.install "/work/root/link"(Vfs.mk(Vfs.Symlink "a")0o777)
let run ?fault ?(mode=O.Return) ?(mutate_mode=false) ?(mutate_tree=false) ?(after_fault=false) ?(cancel=false) ?wide ?depth ?links original directory relative=
 setup ?wide ?depth ?links();let changed=ref false in
 let mutate node=
  if mutate_mode then node.Vfs.mode<-0o755;
  if mutate_tree && not !changed then begin changed:=true;let root=Option.get(Vfs.lookup ~cwd:"/""/work/root")in
   Hashtbl.remove(Vfs.entries root)"z";Vfs.install "/work/root/new"(Vfs.new_file "added")end in
 O.reset ?at:fault ~mode ~mutate();
 let native={A.native with P.native_sort=O.List.sort compare}in
 let ops:(Vfs.node,Pinbox_archive.entry)A.operations={
  A.lookup=(fun cwd path->match O.Vfs.lookup ~follow:false ~cwd path with None->P.Node_missing
   |Some({kind=File _;_}as node)->P.Node_file node|Some({kind=Dir _;_}as node)->P.Node_directory node|Some _->P.Node_other);
  names=(fun node->Hashtbl.fold(fun name _ before->name::before)(Vfs.entries node)[]);
  mode=(fun node->node.Vfs.mode);read=O.Vfs.read_string;
 }in
 let source={P.lookup_node=ops.A.lookup;list_names=ops.names;node_mode=ops.mode;read_data=ops.read;
  sort_paths=native.P.native_sort;make_entry=native.native_entry}in
 let action()=
  let walked=if original then O.walk directory relative[{O.path="before";mode=0o600;data="initial"}]>|=List.map(fun(e:O.entry)->e.path,e.mode,e.data)
   else P.run_with source(fun message->Pinbox.Failed message)directory relative[{Pinbox_archive.path="before";mode=0o600;data="initial"}]>|=List.map(fun(e:Pinbox_archive.entry)->e.path,e.mode,e.data)in
  Lwt.bind walked(fun entries->if after_fault then(O.emit "after"[];raise(O.Primitive_fault "after"))else Lwt.return entries)in
 let invoked=try `Promise(action())with exn->`Throw(show exn)in
 let result=match invoked with `Throw error->`Throw error|`Promise promise->
  if cancel then begin if not(Lwt.is_sleeping promise)then failwith "walk cancellation barrier was not pending";
   O.events:=("cancel outer",[])::!(O.events);Lwt.cancel promise end;
  `Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 let pending=match !(O.pending_read)with None->"none"|Some p->match Lwt.state p with Lwt.Sleep->"pending"|Lwt.Return _->"returned"|Lwt.Fail Lwt.Canceled->"canceled"|Lwt.Fail _->"failed"in
 result,List.rev !(O.events),(snapshot(),pending)
let compare ?fault ?mode ?mutate_mode ?mutate_tree ?after_fault ?cancel ?wide ?depth ?links directory relative=
 let expected=run ?fault ?mode ?mutate_mode ?mutate_tree ?after_fault ?cancel ?wide ?depth ?links true directory relative in
 let actual=run ?fault ?mode ?mutate_mode ?mutate_tree ?after_fault ?cancel ?wide ?depth ?links false directory relative in
 incr checked;if expected<>actual then begin
  Printf.eprintf "walk mismatch #%d %S/%S\n" !checked directory relative;
  let dump(result,events,_)=Printf.eprintf "phase %s\n"(match result with `Throw e->"throw:"^e|`Promise(`Error e)->"promise:"^e|`Promise(`Value values)->String.concat ";"(List.map(fun(p,m,_)->Printf.sprintf "%s:%o"p m)values));
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  dump expected;dump actual;failwith "walk differs"end
let inspect ?mutate_mode ?mutate_tree ?links directory relative=
 List.iter(fun mode->List.iter(fun after_fault->
  compare ~mode ~after_fault ?mutate_mode ?mutate_tree ?links directory relative;
  let _,events,_=run ~mode ~after_fault ?mutate_mode ?mutate_tree ?links true directory relative in
  for fault=0 to List.length events do compare ~fault ~mode ~after_fault ?mutate_mode ?mutate_tree ?links directory relative done
 )[false;true])[O.Return;O.Throw;O.Fail;O.Delay;O.Delay_fail]
let ()=
 List.iter(fun(directory,relative)->inspect directory relative)
 ["/work/root","";"/work/root","a";"/work/root","nested";"/work/root",".git";"/work/empty","";"/missing","";"/work/root/","a";"","work/root/a"];
 inspect ~links:true "/work/root""";inspect ~links:true "/work/root""link";
 inspect ~mutate_mode:true "/work/root""";inspect ~mutate_mode:true "/work/root""a";
 inspect ~mutate_tree:true "/work/root""";
 compare ~wide:5000 "/work/root""";compare ~depth:1000 "/deep""";
 List.iter(fun original->
  let phase mode dir rel=let result,_,_=run ~mode original dir rel in result in
  (match phase O.Throw "/work/root""a"with `Throw _->()|_->failwith "root read invocation newly protected");
  (match phase O.Throw "/work/root"""with `Promise(`Error _)->()|_->failwith "child callback unprotected");
  (match phase O.Delay_fail "/work/root""a"with `Promise(`Error _)->()|_->failwith "delayed map phase changed")
 )[true;false];
 List.iter(fun relative->compare ~mode:O.Pending ~cancel:true ~after_fault:true "/work/root"relative)["";"a"];
 List.iter(fun original->List.iter(fun relative->let result,events,(_,pending)=run ~mode:O.Pending ~cancel:true ~after_fault:true original "/work/root"relative in
  (match result with `Promise(`Error _)->()|_->failwith "canceled walk did not fail its promise");
  if pending<>"canceled"then failwith "walk did not cancel underlying read";
  if not(List.mem("read canceled",[])events)then failwith "missing read cancellation";
  if List.exists(fun(name,_)->name="after")events then failwith "walk continued after cancellation"
 )["";"a"])[true;false];
 Printf.printf "PASS: %d inbox walk traversal/state/effect/fault/unwrapped phase comparisons match original OCaml, including mode snapshots and directory mutations.\n" !checked


let () =
 setup ();
 O.reset ~mode:O.Return ~mutate:(fun _ -> ()) ();
 let original=Lwt_main.run(O.walk "/work/root" "" []) in
 let actual=Lwt_main.run(Pinbox.walk "/work/root" "" []) in
 let old=List.map(fun (e:O.entry)->e.path,e.mode,e.data)original in
 let fresh=List.map(fun (e:Pinbox_archive.entry)->e.path,e.mode,e.data)actual in
 if old<>fresh then failwith "actual Pinbox walk changed raw VFS record assembly";
 print_endline "PASS: actual Pinbox walk matches the original public traversal"
