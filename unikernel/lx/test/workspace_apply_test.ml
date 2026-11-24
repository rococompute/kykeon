module V=Vfs
module T=Workspace_apply_trace
module O=Ocaml_workspace_apply_reference
module A=Workspace_apply_adapter
module P=Workspace_apply
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let rec snapshot seen path (node:V.node)=
 let base=path,node.ino,node.mode,node.mtime,node.nlink,T.kind_text node.kind in
 if List.exists((==)node)seen then[base,"alias",[]]else
 let details,children=match node.kind with
 |V.Dir table->let children=Hashtbl.to_seq table|>List.of_seq|>List.sort(fun(a,_)(b,_)->compare a b)in "",children
 |V.File{data=V.Mem{b;size}}->Printf.sprintf"mem:%d:%s"size(Bytes.to_string b),[]
 |V.File{data=V.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size,[]|_->"",[]in
 (base,details,List.map(fun(name,n)->name,n.V.ino)children)::List.concat_map(fun(name,n)->snapshot(node::seen)(path^"/"^name)n)children
let seed root_kind=
 V.root.kind<-V.Dir(Hashtbl.create ~random:false 16);V.root.mode<-0o755;V.root.mtime<-0.;V.next_ino:=V.root.ino;V.now:=(fun()->0.);
 ignore(V.mkdir_p "/other");V.write_file "/other/keep""outside";
 if root_kind<>0 then begin
  ignore(V.mkdir_p "/work/nested/.git");ignore(V.mkdir_p "/work/.jj");ignore(V.mkdir_p "/work/.git");
  List.iter(fun(path,text)->V.write_file path text)
   ["/work/old","old";"/work/same","before";"/work/nested/remove","gone";"/work/nested/.git/private","nested-private";
    "/work/.git/private","git-private";"/work/.jj/private","jj-private"];
  let work=Option.get(V.lookup ~cwd:"/""/work")in work.mode<-0o711;
  if root_kind=2 then work.kind<-V.File{data=V.Mem{b=Bytes.of_string"root file";size=9}};
  if root_kind=3 then work.kind<-V.Symlink"/other"
 end
let checked_operations (op : ('n,'h,'k,'c,'e) A.operations) : ('n,'h,'k,'c,'e) P.operations = {
 P.parse=op.parse;parts=op.parts;entry_path=op.entry_path;entry_mode=op.entry_mode;entry_data=op.entry_data;
 allocate=op.allocate;make_directory=op.make_directory;kind=op.kind;mode=op.mode;store_mode=op.set_mode;
 store_kind=op.set_kind;now=op.now;store_time=op.set_time;entries=op.entries;find_entry=op.find;
 member=op.member;add_entry=op.add;add_file=op.add_file;remove=op.remove;new_file=op.new_file;
 lookup=op.lookup;install=op.install;fold=op.fold;iter=op.iter;
}
let run ?fault ?(fault_kind=0) ?(root_kind=1) ?(root="/work") ?(mutation=0) bytes original=
 T.reset();seed root_kind;
 let current=V.lookup ~follow:false ~cwd:"/"root in
 let retained=match current with None->[]|Some node->
  (match node.kind with V.Dir table->node::(Hashtbl.to_seq_values table|>List.of_seq)|_->[node])in
 let now=ref 0 in V.now:=(fun()->T.emit("now:"^string_of_int !now);incr now;float_of_int !now);
 let once=ref false and published=ref false in
 let fresh_root()=List.find_opt(fun node->match node.V.kind with V.Dir _->true|_->false)!(T.fresh)in
 T.state:=(fun()->Marshal.to_string(snapshot[]""V.root,List.map(fun node->snapshot[]"retained"node)retained,!(V.next_ino),!now)[]);
 T.hook:=(fun event->
  if String.starts_with ~prefix:"lookup:"event then published:=true;
  if not !once then
  let starts prefix=String.starts_with ~prefix event in
  let trigger=match mutation with 1|2->starts"new-file:"|3|4->starts"fold.key:"|5|6->starts"iter.key:"|7->event="iter.end"|8->starts"now:"|9-> !published && starts"now:"|10->starts"member:"|11->starts"iter.key:"|_->false in
  if trigger then begin once:=true;
   match mutation with
   |1->Option.iter(fun n->n.V.kind<-V.Chr"changed-fresh") (fresh_root())
   |2->Option.iter(fun n->n.V.mode<-0o601)current
   |3->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.replace h "late"(V.mk(V.Chr"late")0o600)|_->())current
   |4->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.remove h "same"|_->())current
   |5->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.replace h "same"(V.mk(V.Builtin"late")0o700)|_->())(fresh_root())
   |6->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.replace h "same"(V.mk(V.Builtin"current-late")0o700)|_->())current
   |7->Option.iter(fun n->n.V.mode<-0o654)(fresh_root())
   |8|9->Option.iter(fun n->n.V.kind<-V.Builtin"clock-change")current
   |10->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.replace h ".git"(V.mk(V.Dir(Hashtbl.create 1))0o700)|_->())(fresh_root())
   |11->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.remove h "same"|_->())(fresh_root())
   |_->()
  end);
 T.fault:=fault;T.inject:=(fun()->match fault_kind with 0->raise T.Fault|1->failwith"workspace injected"|2->invalid_arg"workspace injected"|_->raise(V.Err 20));
 let ops={A.parse=T.entries;parts=T.parts;entry_path=(fun(e:Workspace_protocol.entry)->e.path);
  entry_mode=(fun(e:Workspace_protocol.entry)->e.mode);entry_data=(fun(e:Workspace_protocol.entry)->e.data);
  allocate=T.Hashtbl.create;make_directory=(fun table mode->T.Observed_vfs.mk(V.Dir table)mode);
  kind=(fun node->let kind=node.V.kind in kind,(match kind with V.Dir h->P.Directory h|_->P.Other));
  mode=(fun node->node.V.mode);set_mode=(fun node mode->node.V.mode<-mode);set_kind=(fun node kind->node.V.kind<-kind);
  now=(fun()-> !(V.now)());set_time=(fun node time->node.V.mtime<-time);
  entries=T.Observed_vfs.entries;find=T.Hashtbl.find_opt;member=T.Hashtbl.mem;add=T.Hashtbl.add;
  add_file=T.Observed_vfs.add;remove=T.Hashtbl.remove;new_file=(fun mode data->T.Observed_vfs.new_file ~mode data);
  lookup=T.Observed_vfs.lookup ~follow:false ~cwd:"/";install=T.Observed_vfs.install;
  fold=(fun table callback before->T.Hashtbl.fold(fun name _ acc->callback name acc)table before);
  iter=(fun table callback->T.Hashtbl.iter callback table)}in
 let result=observe(fun()->if original then O.apply root bytes else P.apply (checked_operations ops) root bytes)in
 let fresh=List.map(fun n->snapshot[]"fresh"n)!(T.fresh)in
 let rec collect seen node=if List.exists((==)node)seen then seen else
  let seen=node::seen in match node.V.kind with V.Dir h->Hashtbl.fold(fun _ child seen->collect seen child)h seen|_->seen in
 let fresh_nodes=List.fold_left collect []!(T.fresh)in
 let aliases=List.map(fun old->List.map(fun fresh->old.V.kind==fresh.V.kind)fresh_nodes)retained in
 result,List.rev !(T.events),snapshot[]""V.root,List.map(fun node->snapshot[]"retained"node)retained,fresh,aliases,!(V.next_ino),!now
let check ?fault ?fault_kind ?root_kind ?root ?mutation bytes=
 let old=run ?fault ?fault_kind ?root_kind ?root ?mutation bytes true and fresh=run ?fault ?fault_kind ?root_kind ?root ?mutation bytes false in
 incr checked;if old<>fresh then begin
  Printf.eprintf"Workspace apply mismatch #%d fault=%s mutation=%d\n" !checked(match fault with None->"none"|Some n->string_of_int n)(Option.value mutation~default:0);
  let orv,oe,_,_,_,_,_,_=old and nrv,ne,_,_,_,_,_,_=fresh in
  Printf.eprintf"old=%s new=%s\n"(match orv with Ok()->"ok"|Error e->e)(match nrv with Ok()->"ok"|Error e->e);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length oe)(List.length ne)in first 0 oe ne;failwith"workspace apply differs"end
let frame entries=Workspace_protocol_adapter.encode("workspace-v1"::List.concat_map(fun(path,mode,data)->[path;mode;(match data with None->"directory"|Some _->"file");Option.value data~default:""])entries)
let cases=[[];["same","420",Some"after"];["nested","448",None;"nested/new","420",Some"new"];
 [".git/private","420",Some"host-git";".jj/private","420",Some"host-jj"];
 ["same/child","420",Some"replace file with dir";"nested","420",Some"replace dir with file"];
 ["a","493",None;"a/b","420",Some"child";"a","493",None];
 ["a","420",Some"file";"a/b","420",Some"bad child"];["a/b","420",Some"first";"a","420",Some"conflict"]]
let guest_alias_regression ()=
 let mutate exclusions run=
  let entry=List.hd exclusions in let saved=Bytes.of_string entry in
  Fun.protect ~finally:(fun()->Bytes.blit saved 0(Bytes.unsafe_of_string entry)0(Bytes.length saved))
   (fun()->let bytes=Bytes.unsafe_of_string entry in Bytes.set bytes 1 'x';Bytes.set bytes 2 'x';run())in
 if Workspace.guest_only != Workspace_apply.guest_only then failwith "public exclusion list is not the apply policy list";
 let bytes=frame []in
 let old=mutate O.guest_only(fun()->run bytes true)
 and fresh=mutate Workspace.guest_only(fun()->run bytes false)in
 incr checked;if old<>fresh then failwith "public guest exclusion mutation changed apply policy";
 Printf.printf "PASS: public workspace exclusion identity and mutation match frozen apply\n"
let ()=
 List.iter(fun entries->let bytes=frame entries in for root_kind=0 to 3 do for mutation=0 to 11 do check ~root_kind ~mutation bytes done done)cases;
 List.iter(fun entries->let bytes=frame entries in for mutation=0 to 11 do
  let _,events,_,_,_,_,_,_=run ~mutation bytes true in for fault_kind=0 to 3 do for fault=0 to List.length events do
   check ~fault ~fault_kind ~mutation bytes
  done done done)[List.nth cases 1;List.nth cases 2;List.nth cases 3;List.nth cases 4];
 List.iter(fun root->List.iter(fun entries->check ~root ~root_kind:0(frame entries))cases)["/new/tree";"/";"relative";"/other/child"];
 List.iter(fun bytes->check bytes)["";"bad";Workspace_protocol_adapter.encode["unknown"];frame["../bad","bad",Some"x"]];
 let random=Random.State.make[|0x415050;1729|]in let names=[|"same";"new";"nested";"nested/new";"a/b/c";".git/x";".jj/x";"nested/.git/x";"a";"a/b"|]in
 for _=1 to 2000 do let entries=List.init(Random.State.int random 8)(fun _->
  names.(Random.State.int random(Array.length names)),string_of_int(Random.State.int random 512),if Random.State.bool random then None else Some(String.make(Random.State.int random 30)'x'))in
  check ~mutation:(Random.State.int random 12)~root_kind:(Random.State.int random 4)(frame entries)
 done;
 check(frame(List.init 500(fun i->"wide/p"^string_of_int i,"420",Some"data")));
 check(frame[String.concat"/"(List.init 200(fun _->"deep")),"420",Some"deep data"]);
 guest_alias_regression();
 Printf.printf"PASS: %d workspace apply ordered tree/state/alias/live-callback/fault comparisons matched\n" !checked
