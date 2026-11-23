module T=Vfs_path_trace
module A=Vfs_path_adapter
module O=Ocaml_vfs_path_reference
module Fresh=struct
 include Vfs
 let operations()=let ops=path_operations()in {ops with A.find=T.Hashtbl.find_opt;replace=T.Hashtbl.replace;allocate=T.Hashtbl.create}
 let resolve ?follow ?depth ~cwd path=A.resolve(operations())?follow ?depth ~cwd path
 let lookup ?follow ~cwd path=A.lookup(operations())?follow ~cwd path
 let parent ~cwd path=A.parent(operations())~cwd path
 let entries node=A.entries(operations())node
 let add dir name node=A.add(operations())dir name node
 let mkdir_p path=A.mkdir_p(operations())path
 let install path node=A.install(operations())path node
end
module type FS=sig
 type data=Disk of{off:int;size:int}|Mem of{mutable b:Bytes.t;mutable size:int}
 type kind=File of{mutable data:data}|Dir of(string,node)Hashtbl.t|Symlink of string|Chr of string|Builtin of string
 and node={ino:int;mutable kind:kind;mutable mode:int;mutable mtime:float;mutable nlink:int}
 val root:node val next_ino:int ref val now:(unit->float)ref
 exception Err of int
 val mk:kind->int->node val split:string->string list val normalize:cwd:string->string->string
 val resolve:?follow:bool -> ?depth:int->cwd:string->string->node*string
 val lookup:?follow:bool->cwd:string->string->node option val parent:cwd:string->string->node*string
 val entries:node->(string,node)Hashtbl.t val add:node->string->node->unit
 val mkdir_p:string->node val install:string->node->unit
end
module Test(F:FS)=struct
 let id n=n.F.ino
 let rec snapshot seen path (node:F.node)=
  if List.exists(fun old->old==node)seen then [path,node.ino,node.mode,node.mtime,node.nlink,"alias",[]]else
  let detail,children=match node.kind with
  |F.Dir h->"dir",Hashtbl.to_seq h|>List.of_seq|>List.sort(fun(a,_)(b,_)->compare a b)
  |F.Symlink target->"link:"^target,[]|F.Chr name->"chr:"^name,[]|F.Builtin name->"builtin:"^name,[]
  |F.File{data=F.Mem{b;size}}->Printf.sprintf"mem:%d:%s"size(Bytes.to_string b),[]
  |F.File{data=F.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size,[]in
  (path,node.ino,node.mode,node.mtime,node.nlink,detail,List.map(fun(name,n)->name,n.F.ino)children)::
  List.concat_map(fun(name,n)->snapshot(node::seen)(path^"/"^name)n)children
 let observe f=try Ok(f())with F.Err n->Error("Err:"^string_of_int n)|e->Error(Printexc.to_string e)
 let seed ()=
  F.next_ino:=F.root.ino;F.root.kind<-F.Dir(Hashtbl.create 16);F.root.mode<-0o755;F.root.mtime<-0.;F.root.nlink<-1;
  let direct path node=
   let parts=String.split_on_char '/'path|>List.filter((<>)"")in
   let rec walk dir=function []->()|[name]->Hashtbl.replace(match dir.F.kind with F.Dir h->h|_->assert false)name node
   |p::rest->let h=match dir.F.kind with F.Dir h->h|_->assert false in let next=match Hashtbl.find_opt h p with Some n->n|None->let n=F.mk(F.Dir(Hashtbl.create 8))0o755 in Hashtbl.replace h p n;n in walk next rest in walk F.root parts in
  List.iter(fun p->direct p(F.mk(F.Dir(Hashtbl.create 8))0o755))["/a";"/a/b";"/x";"/work"];
  let file=F.mk(F.File{data=F.Mem{b=Bytes.of_string "payload";size=7}})0o644 in
  direct "/a/file"file;direct "/x/hard"file;
  List.iter(fun(p,target)->direct p(F.mk(F.Symlink target)0o777))
   ["/rel","a/b";"/absolute","/a";"/a/up","../x";"/a/relative","b";
    "/a/root","/";"/a/filelink","file";"/broken","missing";"/loop","/loop";"/loop2","/loop3";"/loop3","/loop2";
    "/a/dot",".";"/empty","";"/dotdot",".."];
  direct "/dev"(F.mk(F.Chr "null")0o600);direct "/builtin"(F.mk(F.Builtin "sh")0o755);
  let shared=F.mk(F.Dir(Hashtbl.create 8))0o700 in direct "/shared"shared;direct "/alias"shared;
  for i=0 to 42 do direct("/chain"^string_of_int i)(F.mk(F.Symlink(if i=42 then"/a/b"else"/chain"^string_of_int(i+1)))0o777)done
 let snapshot_witnesses ()=
  T.reset();seed();F.now:=(fun()->0.);
  let before=snapshot[]""F.root in let nested,_=F.resolve ~cwd:"/""/a/b"in
  nested.mode<-0o654;let changed=snapshot[]""F.root in
  if before=changed then failwith "snapshot misses /a/b mutation";
  ignore(F.mkdir_p "/a/new");let created=snapshot[]""F.root in
  if created=changed || not(List.exists(fun(path,_,_,_,_,_,_)->path="/a/new")created)then
   failwith "snapshot misses /a/new creation"
 let identities text=
  T.reset();let path=Bytes.to_string(Bytes.of_string text)in
  let component=match F.split path with [part]->part==path|_->false in
  let fresh()=F.root.kind<-F.Dir(Hashtbl.create 1);F.now:=(fun()->0.)in
  let key_is_input()=match F.root.kind with F.Dir table->List.exists(fun(key,_)->key==path)(Hashtbl.to_seq table|>List.of_seq)|_->false in
  fresh();ignore(F.mkdir_p path);let mkdir=key_is_input()in
  fresh();F.install path(F.mk(F.Chr "probe")0o644);component,mkdir,key_is_input()
 let run ?fault ?(fault_kind=0) ?(mutate=false) ?(live=0) ?(follow=true) ?(depth=0) ?(cwd="/") path operation=
  T.reset();seed();T.events:=[];T.calls:=0;T.tables:=[];T.fault:=fault;
  T.inject:=(fun()->match fault_kind with 0->raise T.Fault|1->failwith"path injected"|2->invalid_arg"path injected"|3->raise(F.Err 2)|_->raise(F.Err 40));
  let clock=ref 0 in F.now:=(fun()->T.emit("clock:"^string_of_int !clock);incr clock;
   if mutate then (match F.root.kind with F.Dir h->Hashtbl.replace h "clock"(F.mk(F.Builtin(string_of_int !clock))0o700)|_->());float_of_int !clock);
  let extra=F.mk(F.Chr"installed")0o654 in
  let first=ref true in
  let a=match F.root.kind with F.Dir h->Hashtbl.find h "a"|_->assert false in
  T.on_event:=(fun event->if !first && String.starts_with ~prefix:"find:"event then begin
   first:=false;
   match live with
   |1->F.root.kind<-F.File{data=F.Disk{off=0;size=0}}
   |2->a.kind<-F.Symlink "/x"
   |3->a.kind<-F.Dir(Hashtbl.create 1)
   |_->()
  end);

  let result=observe(fun()->match operation with
  |0->String.concat"|"(F.split path)
  |1->F.normalize ~cwd path
  |2->let n,p=F.resolve ~follow ~depth ~cwd path in Printf.sprintf"%d:%s"(id n)p
  |3->(match F.lookup ~follow ~cwd path with None->"none"|Some n->"some:"^string_of_int(id n))
  |4->let n,name=F.parent ~cwd path in Printf.sprintf"%d:%s"(id n)name
  |5->string_of_int(id(F.mkdir_p path))
  |6->F.install path extra;"installed"
  |7->let n,_=F.resolve ~follow ~depth ~cwd path in let h=F.entries n in string_of_int(Hashtbl.length h)
  |_->let n,_=F.resolve ~follow ~depth ~cwd path in F.add n "added"extra;"added")in
  result,List.rev !(T.events),snapshot[]""F.root,!(F.next_ino),!clock
end
module Old=Test(O)
module New=Test(Fresh)
let checked=ref 0
let check ?fault ?fault_kind ?mutate ?live ?follow ?depth ?cwd path operation=
 let old=Old.run ?fault ?fault_kind ?mutate ?live ?follow ?depth ?cwd path operation and fresh=New.run ?fault ?fault_kind ?mutate ?live ?follow ?depth ?cwd path operation in
 incr checked;if old<>fresh then begin
  Printf.eprintf"VFS path mismatch #%d op=%d path=%S cwd=%S follow=%b depth=%d fault=%s\n" !checked operation path(Option.value cwd~default:"/")(Option.value follow~default:true)(Option.value depth~default:0)(match fault with None->"none"|Some n->string_of_int n);
  let ore,oe,_,_,_=old and nre,ne,_,_,_=fresh in
  Printf.eprintf"old=%s new=%s\n"(match ore with Ok s->s|Error e->e)(match nre with Ok s->s|Error e->e);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length oe)(List.length ne)in first 0 oe ne;failwith"VFS path differs"end
let allocation_regressions ()=
 Old.snapshot_witnesses();New.snapshot_witnesses();
 let measure f path=
  Gc.full_major();let allocated=Gc.allocated_bytes()and started=Sys.time()in
  let result=f path in let seconds=Sys.time()-.started and bytes=Gc.allocated_bytes()-.allocated in
  result,bytes,seconds in
 List.iter(fun mib->let size=mib*1024*1024 in List.iter(fun byte->let path=String.make size byte in
  let old,old_bytes,old_seconds=measure O.split path in
  let fresh,new_bytes,new_seconds=measure A.split path in
  if old<>fresh then failwith "large split values differ";
  if new_bytes>2.*.old_bytes+.4096. then failwith(Printf.sprintf"split allocation regression at %d MiB %C: old %.0f / new %.0f"mib byte old_bytes new_bytes);
  Printf.printf "VFS split %d MiB %C: old %.0f B %.4fs; Source %.0f B %.4fs\n%!"mib byte old_bytes old_seconds new_bytes new_seconds
 )['x';'/'])[16;64];
 List.iter(fun text->let old=Old.identities text and fresh=New.identities text in
  if old<>(true,true,true)||fresh<>old then failwith "component or mkdir/install table-key identity changed")
 ["single-component";"..";"heap-key-123"];
 Printf.printf "PASS: 16/64 MiB split allocation and component/mkdir/install-key identities match original\n"
let ()=
 List.iter(fun path->for operation=0 to 8 do List.iter(fun follow->List.iter(fun cwd->check ~follow ~cwd path operation)["/";"/a";"/missing";"relative"])[false;true]done)
 ["";"/";"//";".";"..";"/../../a";"a//./b/";"/a/b";"/a/file";"/a/file/sub";"/rel";"/rel/z";"/a/up/hard";"/absolute/../dev";
  "/broken";"/broken/x";"/loop";"/loop2";"/a/dot";"/empty";"/dotdot";"/a/root";"/a/filelink";"/a/filelink/x";"/dev";"/builtin";"/shared/new";"/alias/new";"/chain0";"/chain2";"/chain3";"\000/\255"];
 List.iter(fun depth->List.iter(fun follow->List.iter(fun path->check ~follow ~depth path 2)(["";"/";"/a/b";"/chain40"]@(if depth<(-100)then[]else["/loop"])))[false;true])[min_int;-1;0;1;39;40;41;max_int];
 List.iter(fun path->for operation=2 to 8 do let _,events,_,_,_=Old.run ~mutate:true path operation in
  for fault_kind=0 to 4 do for fault=0 to List.length events do check ~fault ~fault_kind ~mutate:true path operation done done
 done)["/a/b";"/missing/new";"/rel/new";"/a/filelink";"/loop";"/";"../x"]; 
 let random=Random.State.make[|0x564653;1729|]in
 let atoms=[|"";".";"..";"a";"b";"file";"rel";"up";"absolute";"broken";"loop";"shared";"alias";"dev";"\000";"\255"|]in
 for _=1 to 10000 do
  let path=String.concat"/"(List.init(Random.State.int random 10)(fun _->atoms.(Random.State.int random(Array.length atoms))))in
  check ~follow:(Random.State.bool random)~cwd:atoms.(Random.State.int random(Array.length atoms))~mutate:(Random.State.bool random)path(Random.State.int random 9)
 done;
 for live=1 to 3 do List.iter(fun path->for operation=2 to 8 do check ~live ~mutate:true path operation done)
 ["/a/b";"/a/new";"/missing";"/rel/new";"/x"]done;
 for a=0 to 255 do for b=0 to 255 do
  let path=String.init 2(function 0->Char.chr a|_->Char.chr b)in check path 0;check ~cwd:"/a"path 1
 done done;
 List.iter(fun path->check path 0;check path 1)
  [String.make(1024*1024)'x';String.make(1024*1024)'/';String.concat"/"(List.init 20000(fun i->if i mod 3=0 then".."else"component"))];
 allocation_regressions();
 Printf.printf"PASS: %d VFS namespace result/state/alias/table/clock/fault cases matched\n" !checked
