module P=Shell_transfer
module A=Shell_transfer
module Frozen=Shell_transfer_adapter
module O=Ocaml_shell_transfer_reference
let frozen_clone (ops : (_,_,_,_,_,_) A.clone_effects) = {
 Frozen.view=ops.view;table_size=ops.table_size;create_table=ops.create_table;
 iter=ops.iter;replace=ops.replace;mode=ops.mode;subbytes=ops.subbytes;
 make_directory=ops.make_directory;make_memory=ops.make_memory;make_disk=ops.make_disk;
 make_other=ops.make_other;get_mtime=ops.get_mtime;put_mtime=ops.put_mtime
}
let frozen_transfer (ops : (_,_,_) A.effects) = {
 Frozen.lookup=ops.lookup;kind=ops.kind;resolve=ops.resolve;
 parent=ops.parent;is_vfs_error=ops.is_vfs_error;absolute=ops.absolute;basename=ops.basename;
 join=ops.join;entries=ops.entries;find=ops.find;remove=ops.remove;add=ops.put_node;
 copy=ops.copy_node;now=ops.now;mtime=ops.mtime;report=ops.report
}
let original_copy ops = O.copy (frozen_clone ops)
let original_run ops = O.run (frozen_transfer ops)
let ()=if Array.length Sys.argv=2 && Sys.argv.(1)="--identity-clone"then begin
 List.iter(fun engine->
  let disk=Vfs.Disk{off=19;size=31}and kind=Vfs.Symlink"destination"in
  let original=Vfs.mk(Vfs.File{data=disk})0o640 in
  (match(engine original).Vfs.kind with Vfs.File{data}when data==disk->()|_->failwith"disk data identity changed");
  let original=Vfs.mk kind 0o777 in
  if(engine original).Vfs.kind!=kind then failwith"other kind identity changed";
  let bytes=Bytes.of_string"original"in let original=Vfs.mk(Vfs.File{data=Vfs.Mem{b=bytes;size=4}})0o600 in
  (match(engine original).Vfs.kind with Vfs.File{data=Vfs.Mem{b;size}}when b!=bytes && Bytes.to_string b="orig" && size=4->()|_->failwith"memory copy independence changed")
 )[O.raw_copy;Shell.copy_node];Printf.printf"shell clone: raw original/storage identity passed\n%!";exit 0
end
let ()=if Array.length Sys.argv=3 && Sys.argv.(1)="--heap-clone"then begin
 let size=int_of_string Sys.argv.(2)in let original=Vfs.new_file(String.make size 'x')in
 Gc.full_major();let before=Gc.allocated_bytes()in let copied=Shell.copy_node original in
 let allocated=Gc.allocated_bytes()-.before in
 if Vfs.size copied<>size || allocated>float_of_int(2*size+1048576)then failwith"clone materialized per-byte lists";
 Printf.printf"clone heap probe: bytes=%d allocated=%.0f\n%!"size allocated;exit 0
end
let make ~fault ~kind ~mutation fixture=
 Vfs.next_ino:=0;
 let nodes=ref[]and tables=ref[]and buffers=ref[]and disks=ref[]and others=ref[]and events=ref[]and remaining=ref fault in
 let log event=events:=event::!events;match !remaining with None->()|Some 0->raise(if kind mod 3=0 then Failure"clone primitive fault"else if kind mod 3=1 then Vfs.Err 5 else Invalid_argument"clone primitive fault")|Some n->remaining:=Some(n-1)in
 let identify registry value=let rec find index=function []->registry:= !registry@[value];index|other::rest->if other==value then index else find(index+1)rest in find 0 !registry in
 let table_id=identify tables and buffer_id=identify buffers and disk_id=identify disks and other_id=identify others in
 let register node=nodes:=node::!nodes;node in
 let node kind=register(Vfs.mk kind 0o640)in
 let mem ?size text=let b=Bytes.of_string text in ignore(buffer_id b);node(Vfs.File{data=Vfs.Mem{b;size=Option.value size~default:(Bytes.length b)}})in
 let dir children=let table=Hashtbl.create 4 in ignore(table_id table);List.iter(fun(name,node)->Hashtbl.replace table name node)children;node(Vfs.Dir table)in
 let disk ()=let data=Vfs.Disk{off=19;size=31}in ignore(disk_id data);node(Vfs.File{data})in
 let other ()=let kind=Vfs.Symlink"target"in ignore(other_id kind);node kind in
 let root=match fixture mod 8 with
 |0->mem"abc"|1->mem~size:2"abcdef"|2->disk()|3->other()
 |4->dir["a",mem"one";"nested",dir["b",disk();"link",other()]]
 |5->dir[]|6->mem~size:(-1)"abc"|_->mem~size:7"abc"in
 List.iter(fun (node:Vfs.node)->node.mtime<-float_of_int(node.ino*7))!nodes;
 let id (node:Vfs.node)=node.ino in
 let after event=if kind>=3 then log(event^":written")in
 let base=Shell.copy_effects in
 let effects={A.view=(fun source->log("view:"^string_of_int(id source));base.A.view source);
  table_size=(fun table->log("size:"^string_of_int(table_id table));base.A.table_size table);
  create_table=(fun size->log("create:"^string_of_int size);let table=base.A.create_table size in ignore(table_id table);if mutation=1 then root.Vfs.mode<-0o777;after"create";table);
  iter=(fun each table->log("iter:"^string_of_int(table_id table));base.A.iter each table);
  replace=(fun table name node->log("replace:"^string_of_int(table_id table)^":"^name^":"^string_of_int(id node));base.A.replace table name node;after"replace");
  mode=(fun source->log("mode:"^string_of_int(id source));base.A.mode source);
  subbytes=(fun bytes size->log("subbytes:"^string_of_int(buffer_id bytes)^":"^string_of_int size);if mutation=2 then root.Vfs.mode<-0o777;let bytes=base.A.subbytes bytes size in ignore(buffer_id bytes);after"subbytes";bytes);
  make_directory=(fun table mode->log("make-dir:"^string_of_int(table_id table)^":"^string_of_int mode);let node=register(base.A.make_directory table mode)in after"make-dir";node);
  make_memory=(fun bytes size mode->log(Printf.sprintf"make-memory:%d:%d:%d"(buffer_id bytes)size mode);let node=register(base.A.make_memory bytes size mode)in if mutation=3 then root.Vfs.mtime<-91.;after"make-memory";node);
  make_disk=(fun data mode->log(Printf.sprintf"make-disk:%d:%d"(disk_id data)mode);let node=register(base.A.make_disk data mode)in after"make-disk";node);
  make_other=(fun kind mode->log(Printf.sprintf"make-other:%d:%d"(other_id kind)mode);let node=register(base.A.make_other kind mode)in after"make-other";node);
  get_mtime=(fun source->log("get-mtime:"^string_of_int(id source));base.A.get_mtime source);
  put_mtime=(fun source value->log(Printf.sprintf"put-mtime:%d:%g"(id source)value);base.A.put_mtime source value;after"put-mtime");
 }in
 let snapshot result=
  let shape (node:Vfs.node)=node.ino,node.mode,node.mtime,(match node.kind with
   |Vfs.Dir table->"dir:"^string_of_int(table_id table)
   |Vfs.File{data=Vfs.Mem{b;size}}->Printf.sprintf"mem:%d:%d"(buffer_id b)size
   |Vfs.File{data=(Vfs.Disk _ as data)}->"disk:"^string_of_int(disk_id data)
   |other->"other:"^string_of_int(other_id other))in
  result,List.rev !events,List.map shape(List.rev !nodes),
  List.map(fun table->List.sort compare(List.of_seq(Hashtbl.to_seq table)|>List.map(fun(name,node)->name,id node)))!tables,
  List.map Bytes.to_string !buffers
 in root,effects,snapshot
let checked=ref 0
let check ?fault?(kind=0)?(mutation=0)fixture=
 incr checked;
 let run engine=
  let root,effects,snapshot=make~fault~kind~mutation fixture in
  let result=try let node=engine effects root in `Node node.Vfs.ino with error->`Thrown(Printexc.to_string error)in snapshot result in
 let old=run original_copy and fresh=run A.copy in
 if old<>fresh then failwith(Printf.sprintf"clone mismatch #%d fixture=%d kind=%d mutation=%d fault=%s old=%s new=%s"!checked fixture kind mutation(match fault with None->"none"|Some n->string_of_int n)(Marshal.to_string old[]|>String.escaped)(Marshal.to_string fresh[]|>String.escaped))
let ()=
 for fixture=0 to 7 do List.iter(fun mutation->check~mutation fixture;List.iter(fun kind->for fault=0 to 95 do check~fault~kind~mutation fixture done)[0;1;2;3;4;5])[0;1;2;3]done;
 Printf.printf"shell clone: %d results/nodes/tables/storage identities/ordered primitive fault prefixes passed\n%!"!checked

open Lwt.Infix
exception Exit of int
let context=Lwt.new_key()
type world={mutable cwd:string;events:string list ref;pending:(unit->unit)Queue.t;errors:Buffer.t;copies:Vfs.node list ref;mutable now:float;buffers:Bytes.t list ref;disks:Vfs.data list ref;kinds:Vfs.kind list ref}
let transfer_world ~engine ~mode ~fault ~kind ~mutation fixture=
 Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 16);
 let install path node=Vfs.install path node;node in
 let src=install"/src"(Vfs.new_file"source")in src.Vfs.mtime<-11.;
 ignore(install"/other"(Vfs.new_file"other"));
 let directory=Vfs.mkdir_p"/dir"in
 ignore(Vfs.mkdir_p"/next");ignore(install"/next/src"(Vfs.new_file"next-source"));ignore(Vfs.mkdir_p"/next/dir");
 let tree=Vfs.mkdir_p"/tree"in ignore(install"/tree/child"(Vfs.new_file"child"));ignore(install"/tree/link"(Vfs.mk(Vfs.Symlink"/src")0o777));
 ignore(install"/tree/disk"(Vfs.mk(Vfs.File{data=Vfs.Disk{off=19;size=31}})0o600));
 ignore(install"/link"(Vfs.mk(Vfs.Symlink"/src")0o777));
 if fixture mod 3=1 then ignore(install"/dir/src"(Vfs.new_file"existing"));
 if fixture mod 3=2 then ignore(Vfs.mkdir_p"/dir/src");
 let events=ref[]and remaining=ref fault and pending=Queue.create()in
 let world={cwd="/";events;pending;errors=Buffer.create 64;copies=ref[];now=43.;buffers=ref[];disks=ref[];kinds=ref[]}in
 let failure()=match kind mod 4 with 0->Failure"transfer primitive fault"|1->Vfs.Err 5|2->Invalid_argument"transfer primitive fault"|_->Exit 37 in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(failure())|Some n->remaining:=Some(n-1)in
 let after event=if kind>=4 then log(event^":written")in
 let id (node:Vfs.node)=string_of_int node.ino in
 let effects={A.lookup=(fun path->log("lookup:"^path^":"^world.cwd);let value=Vfs.lookup~cwd:world.cwd path in if mutation=1 then world.cwd<-"/next";value);
  kind=(fun (node:Vfs.node)->match node.kind with Vfs.Dir _->P.Node_directory|Vfs.File _->P.Node_file|_->P.Node_other);
  resolve=(fun~follow path->log("resolve:"^string_of_bool follow^":"^path^":"^world.cwd);let found=Vfs.resolve~follow~cwd:world.cwd path in if mutation=2 then world.cwd<-"/next";found);
  parent=(fun path->log("parent:"^path^":"^world.cwd);let found=Vfs.parent~cwd:world.cwd path in if mutation=3 then world.cwd<-"/next";if mutation=10 && path="src"then raise(Vfs.Err 2);found);
  is_vfs_error=(function Vfs.Err _->true|_->false);
  absolute=(fun path->log("absolute:"^path^":"^world.cwd);let found=Vfs.normalize~cwd:world.cwd path in if mutation=5 then src.Vfs.kind<-Vfs.Dir(Hashtbl.create 0);found);
  basename=(fun path->log("basename:"^path);Filename.basename path);
  join=(fun directory name->log("join:"^directory^":"^name);Cmd.join directory name);
  entries=(fun directory->log("entries:"^id directory);Vfs.entries directory);
  find=(fun table name->log("find:"^name);let value=Hashtbl.find_opt table name in if mutation=4 then src.Vfs.kind<-Vfs.Dir(Hashtbl.create 0);value);
  remove=(fun table name->log("remove:"^name);Hashtbl.remove table name;if mutation=9 then raise(Vfs.Err 5);after"remove");
  put_node=(fun directory name node->log("add:"^id directory^":"^name^":"^id node);Vfs.add directory name node;after"add");
  copy_node=(fun node->log("copy:"^id node);let copied=engine Shell.copy_effects node in world.copies:=copied::!(world.copies);if mutation=7 then world.now<-99.;after"copy";copied);
  now=(fun()->log"now";world.now);
  mtime=(fun node time->log("mtime:"^id node^":"^string_of_float time);node.Vfs.mtime<-time;if mutation=8 then directory.Vfs.kind<-Vfs.File{data=Vfs.Mem{b=Bytes.empty;size=0}};after"mtime");
  report=(fun message->
   log("report:"^message);let action()=Buffer.add_string world.errors message;if mutation=6 then world.cwd<-"/next";if kind>=4 then log"reported"in
   match mode with 0->action();Lwt.return_unit|1->let p,w=Lwt.wait()in Queue.add(fun()->try action();Lwt.wakeup w()with error->Lwt.wakeup_exn w error)pending;p
   |2->Lwt.fail(Failure"report rejected")|3->raise(Failure"report threw")|_->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"report rejected"))pending;p);
 }in
 ignore tree;world,effects
let transfer_snapshot world result=
 let identify registry value=let rec find index=function []->registry:= !registry@[value];index|other::rest->if other==value then index else find(index+1)rest in find 0 !registry in
 let seen=Hashtbl.create 16 and values=ref[]in
 let rec visit (node:Vfs.node)=if not(Hashtbl.mem seen node.ino)then begin Hashtbl.add seen node.ino();
  let shape=match node.kind with
   |Vfs.Dir table->let entries=List.sort compare(List.of_seq(Hashtbl.to_seq table))in List.iter(fun(_,node)->visit node)entries;`Directory(List.map(fun(name,(node:Vfs.node))->name,node.ino)entries)
   |Vfs.File{data=Vfs.Mem{b;size}}->`Memory(identify world.buffers b,Bytes.to_string b,size)
   |Vfs.File{data=(Vfs.Disk _ as data)}->`Disk(identify world.disks data)
   |kind->`Other(identify world.kinds kind)in
  values:=(node.ino,node.mode,node.mtime,shape)::!values end in
 visit Vfs.root;List.iter visit(List.rev !(world.copies));
 let outcome=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise promise->match Lwt.state promise with Lwt.Return rc->"Return:"^string_of_int rc|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
 outcome,world.cwd,Vfs.next_ino.contents,List.sort compare !values,List.rev !(world.events),Buffer.contents world.errors,Queue.length world.pending
let transfer_observe world start=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let states=ref[transfer_snapshot world result]in
 while not(Queue.is_empty world.pending)do let resolve=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver:"^Printexc.to_string error)::!(world.events));states:=transfer_snapshot world result::!states done;
 List.rev !states
let transfers=ref 0
let check_transfer ?fault?(kind=0)?(mutation=0)?(mode=0)?(fixture=0)name args=
 incr transfers;
 let run copier engine=
  let world,effects=transfer_world~engine:copier~mode~fault~kind~mutation fixture in transfer_observe world(fun()->engine effects name args)in
 let expected=run original_copy original_run and actual=run A.copy A.run in
 if expected<>actual then failwith(Printf.sprintf"transfer mismatch #%d name=%s args=%s fault=%s kind=%d mutation=%d mode=%d old=%s new=%s"!transfers name(String.concat"|"args)(match fault with None->"none"|Some n->string_of_int n)kind mutation mode(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let ()=
 let fixtures=[[];["src"];["src";"dest"];["src";"dir"];["src";"other";"dir"];["missing";"src";"dir"];
  ["-n";"src";"dir"];["-T";"src";"dir"];["-r";"tree";"dir"];["tree";"dir"];["-a";"tree";"dest"];["-p";"src";"dest"];
  ["-r";"tree";"tree/inside"];["-r";"tree";"tree"];["link";"dest"];["tree/";"dir"];["src";"missing/dest"];
  ["-t";"dir";"src";"other"];["--target-directory=dir";"src"];["-t";"dir"];["--";"-r";"tree";"dir"];["-t"];
  ["--target-directory=";"src"];["--unknown";"src";"dir"];["--target-directory"];["src";"--target-directory"];["src";"dest";"--target-directory"];["-t";"dir";"src";"--target-directory"]]in
 List.iter(fun name->List.iter(fun args->for fixture=0 to 2 do List.iter(fun mutation->check_transfer~fixture~mutation name args)[0;1;2;3;4;5;6;7;8;9;10]done)fixtures)["cp";"mv"];
 List.iter(fun name->List.iter(fun args->List.iter(fun kind->for fault=0 to 50 do List.iter(fun mode->check_transfer~kind~fault~mode~mutation:7 name args)[0;1]done)[0;1;2;3;4;5;6;7])fixtures)["cp";"mv"];
 List.iter(fun args->List.iter(fun mode->check_transfer~mode "cp"args)[0;1;2;3;4])fixtures;
 let random=Random.State.make[|72;925|]in let atoms=["";"src";"dir";"dest";"other";"tree";"tree/";"tree/child";"link";"missing";"missing/out";"-r";"-n";"-a";"-T";"-t";"--target-directory=dir";"--target-directory";"--";"--unknown"]in
 for _=1 to 5000 do let args=List.init(Random.State.int random 9)(fun _->List.nth atoms(Random.State.int random(List.length atoms)))in
  check_transfer~mode:(Random.State.int random 2)~fixture:(Random.State.int random 3)~mutation:(Random.State.int random 11)(if Random.State.bool random then"cp"else"mv")args done;
 Printf.printf"shell transfer: %d full filesystem/outcome/effect/async phase comparisons passed\n%!"!transfers

let ()=
 List.iter(fun size->let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--heap-clone";string_of_int size|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"clone heap probe failed"
 )[16777216;67108864]

let ()=
 let table=Hashtbl.create 8192 in
 for index=0 to 4999 do Hashtbl.replace table(string_of_int index)(Vfs.new_file"x")done;
 let source=Vfs.mk(Vfs.Dir table)0o751 in source.Vfs.mtime<-91.;
 List.iter(fun engine->let copied=engine source in match copied.Vfs.kind with
 |Vfs.Dir target when target!=table && Hashtbl.length target=5000 && copied.mode=0o751 && copied.mtime=91.->
  Hashtbl.iter(fun name node->let child=Hashtbl.find target name in if child==node then failwith"directory clone retained child node";match node.Vfs.kind,child.Vfs.kind with
   |Vfs.File{data=Vfs.Mem{b=old;_}},Vfs.File{data=Vfs.Mem{b=fresh;_}}when old!=fresh && old=fresh->()|_->failwith"directory child storage clone changed")table
 |_->failwith"large directory clone changed"
 )[O.raw_copy;Shell.copy_node];
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);Vfs.install"/src"(Vfs.new_file"original");ignore(Vfs.mkdir_p"/dir");
 let output=Buffer.create 32 in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ text->Buffer.add_string output text;Lwt.return_unit)
  ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let rc=Lwt_main.run(Shell.run io("cp"::List.init 10000(fun _->"src")@["dir"]))in
 if rc<>0 || Buffer.contents output<>"" || Lwt_main.run(Vfs.read_string(fst(Vfs.resolve~cwd:"/""/dir/src")))<>"original"then failwith"large source loop changed";
 Printf.printf"shell transfer: 5000-child live-table cloning and 10000-source loop passed\n%!"

let ()=
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);Vfs.install"/src"(Vfs.new_file"original");ignore(Vfs.mkdir_p"/dir");
 let output=Buffer.create 32 in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ text->Buffer.add_string output text;Lwt.return_unit)
  ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let source=fst(Vfs.resolve~cwd:"/""/src")in source.Vfs.mtime<-7.;Vfs.now:=(fun()->99.);
 let rc=Lwt_main.run(Shell.run io["cp";"-p";"src";"dir"])in let copied=fst(Vfs.resolve~cwd:"/""/dir/src")in
 if rc<>0 || copied==source || copied.Vfs.mtime<>7. then failwith"production preserved cp metadata changed";
 let rc=Lwt_main.run(Shell.run io["mv";"src";"moved"])in
 if rc<>0 || fst(Vfs.resolve~cwd:"/""/moved")!=source || Vfs.lookup~cwd:"/""/src"<>None then failwith"production mv node identity/removal changed";
 let rc=Lwt_main.run(Shell.run io["cp";"moved";"fresh"])in
 if rc<>0 || (fst(Vfs.resolve~cwd:"/""/fresh")).Vfs.mtime<>99. then failwith"production fresh cp clock changed";
 Printf.printf"shell transfer: production preserve/fresh timestamp and mv node identity passed\n%!"

let ()=
 let run copier=
  Vfs.next_ino:=2;
  let table=Hashtbl.create 4 in Hashtbl.add table"a"(Vfs.new_file"a");Hashtbl.add table"b"(Vfs.new_file"b");
  let root=Vfs.mk(Vfs.Dir table)0o640 and visited=ref[]and changed=ref false in
  let base=Shell.copy_effects in
  let effects={base with A.replace=(fun target name node->visited:=name::!visited;base.A.replace target name node;
   if not !changed then begin changed:=true;Hashtbl.remove table"b";Hashtbl.replace table"late"(Vfs.new_file"late");root.Vfs.mode<-0o751;root.Vfs.mtime<-91.;root.Vfs.kind<-Vfs.Symlink"changed"end)}in
  let copied=copier effects root in
  match copied.Vfs.kind with Vfs.Dir target->List.rev !visited,copied.mode,copied.mtime,List.sort compare(List.of_seq(Hashtbl.to_seq target)|>List.map(fun(name,(node:Vfs.node))->name,node.ino))|_->failwith"captured directory view was lost"in
 if run original_copy<>run A.copy then failwith"live Hashtbl iteration or mode/mtime read order changed";
 Printf.printf"shell clone: live table mutation, captured directory handle and later mode/mtime reads matched\n%!"

let ()=
 let run copier engine=
  let world,effects=transfer_world~engine:copier~mode:0~fault:None~kind:0~mutation:0 0 in
  let pending,_=Lwt.task()in let effects={effects with A.report=(fun _->pending)}in
  let promise=engine effects"cp"["src";"missing";"other";"dir"]in
  let before=transfer_snapshot world(`Promise promise)in Lwt.cancel promise;before,transfer_snapshot world(`Promise promise)in
 if run original_copy original_run<>run A.copy A.run then failwith"report cancellation rolled back prior copies or continued later sources";
 Printf.printf"shell transfer: pending diagnostic cancellation retained prior filesystem effects and stopped later sources\n%!"

let ()=
 List.iter(fun args->
  let run copier engine=
   let world,effects=transfer_world~engine:copier~mode:0~fault:None~kind:0~mutation:0 0 in
   let rc=Lwt_main.run(engine effects"cp"args)in
   rc,Buffer.contents world.errors,Vfs.lookup~cwd:"/""/--target-directory"<>None,Vfs.lookup~cwd:"/""/dest"<>None
  in
  let old=run original_copy original_run and fresh=run A.copy A.run in
  if old<>fresh then failwith"dangling long target option changed exact original behavior";
  let status,_,created,destination=fresh in
  if created || (args=["src";"--target-directory"] && (status<>1 || destination)) || (args=["src";"dest";"--target-directory"] && (status<>0 || not destination))then failwith"dangling long target option created wrong file/status"
 )[ ["src";"--target-directory"];["src";"dest";"--target-directory"] ];
 Printf.printf"shell transfer: dangling long target option exact reference statuses/files passed\n%!"

let () =
 let frozen_copy ops = Frozen.copy (frozen_clone ops) in
 let frozen_run ops = Frozen.run (frozen_transfer ops) in
 let run ~mode ~fault ~kind copier engine =
  let world,effects=transfer_world ~engine:copier ~mode ~fault ~kind ~mutation:7 0 in
  transfer_observe world (fun () -> engine effects "cp" ["src";"missing";"other";"dir"])
 in
 for mode = 0 to 4 do
  for attempt = 0 to 35 do
   let fault = if attempt = 35 then None else Some attempt in
   for kind = 0 to 7 do
    let old = run ~mode ~fault ~kind frozen_copy frozen_run in
    let fresh = run ~mode ~fault ~kind A.copy A.run in
    if old <> fresh then failwith "frozen shell transfer promise, scope or partial mutation changed"
   done
  done
 done;
 Printf.printf "shell transfer: 1440 frozen adapter comparisons including failure phases and scope passed\n%!"
