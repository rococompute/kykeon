open Lwt.Infix
module V=Vfs
module T=Workspace_snapshot_trace
module O=Ocaml_workspace_snapshot_reference
module A=Workspace_snapshot_adapter
module P=Workspace_snapshot
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let kind_tag=function V.Dir h->"dir:"^string_of_int(Hashtbl.length h)|V.File _->"file"|V.Symlink t->"link:"^t|V.Chr t->"chr:"^t|V.Builtin t->"builtin:"^t
let snapshot root=
 let rec loop todo seen before=match todo with []->List.rev before|(path,node)::tail->
  let base=path,node.V.ino,node.mode,node.mtime,node.nlink,kind_tag node.kind in
  if List.exists((==)node)seen then loop tail seen((base,"alias",[])::before)else
  let details,children=match node.kind with
  |V.Dir h->"",Hashtbl.to_seq h|>List.of_seq|>List.sort(fun(a,_)(b,_)->compare a b)
  |V.File{data=V.Mem{b;size}}->Printf.sprintf"mem:%d:%s"size(Bytes.to_string b),[]
  |V.File{data=V.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size,[]|_->"",[]in
  let todo=List.fold_right(fun(name,child)rest->(path^"/"^name,child)::rest)children tail in
  loop todo(node::seen)((base,details,List.map(fun(name,n)->name,n.V.ino)children)::before)
 in loop["",root][] []
let seed ?(root_kind=1) ?(wide=0) ?(deep=0) ?(cycle=false) ?(odd=false) ?declared()=
 V.root.kind<-V.Dir(Hashtbl.create ~random:false 16);V.root.mode<-0o755;V.root.mtime<-0.;V.next_ino:=V.root.ino;V.now:=(fun()->0.);
 let payloads=ref[]in
 let file data=let n=V.new_file data in n.mode<-0o10644;payloads:=(n,data)::!payloads;
  Option.iter(fun size->n.kind<-V.File{data=V.Disk{off=7;size}})declared;n in
 let install path data=V.install path(file data)in
 if root_kind<>0 then begin
  ignore(V.mkdir_p "/work/nested/.git");ignore(V.mkdir_p "/work/.git");ignore(V.mkdir_p "/work/.jj");
  List.iter(fun(path,data)->install path data)["/work/a","alpha";"/work/b","beta";"/work/nested/z","zed";
   "/work/nested/.git/private","nested-meta";"/work/.jj/private","jj-meta"];
  V.install "/work/.git/unsupported"(V.mk(V.Chr"hidden")0o600);
  let work=Option.get(V.lookup ~cwd:"/""/work")in work.mode<-0o10711;
  if root_kind=2 then work.kind<-V.File{data=V.Mem{b=Bytes.of_string"file root";size=9}};
  if root_kind=3 then work.kind<-V.Symlink"/work/nested";
  if root_kind=4 then V.install "/work/nested/device"(V.mk(V.Chr"tty")0o600);
  if root_kind=1 then begin
   let h=V.entries work in Hashtbl.add h "hard"(Option.get(V.lookup ~cwd:"/""/work/a"));
   if odd then begin
    List.iter(fun name->Hashtbl.add h name(file("data:"^name)))["";".";"..";"a/b";"nul\000key";"\255"];
    Hashtbl.add h "a"(file"shadow-a")end;
   if wide>0 then begin Hashtbl.reset h;for i=0 to wide-1 do Hashtbl.add h(Printf.sprintf"f%06d"i)(file"")done end;
   if deep>0 then begin Hashtbl.reset h;let current=ref work in
    for _=1 to deep do let node=V.mk(V.Dir(Hashtbl.create ~random:false 1))0o755 in Hashtbl.add(V.entries !current)"d"node;current:=node done;
    Hashtbl.add(V.entries !current)"leaf"(file"deep")end;
   if cycle then begin Hashtbl.reset h;Hashtbl.add h "loop"work end
  end
 end;!payloads
let promise_view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"
let run ?fault ?(fault_kind=0) ?(root_kind=1) ?(root="/work") ?(mode=0) ?(mutation=0) ?(wide=0) ?(deep=0) ?(cycle=false) ?(odd=false)
 ?declared ?payload ?(cancel=false) original=
 T.reset();let payloads=seed ~root_kind ~wide ~deep ~cycle ~odd ?declared()in
 let payload=Option.map(fun s->Bytes.to_string(Bytes.of_string s))payload in
 let work=V.lookup ~follow:false ~cwd:"/"root in
 let watched=List.filter_map(V.lookup ~follow:false ~cwd:"/")[root;root^"/a";root^"/nested"]in
 let pending=ref[]and reads=ref 0 and first=ref true in
 T.state:=(fun()->Marshal.to_string(List.map(fun n->n.V.ino,n.mode,kind_tag n.kind)watched,!reads)[]);
 T.read:=(fun node->let call= !reads in incr reads;let name="read:"^string_of_int node.V.ino in T.emit(name^".start");
  let finish()=T.emit(name^".finish");Option.value payload ~default:(match List.find_opt(fun(n,_)->n==node)payloads with Some(_,s)->s|_->"")in
  let selected=if mode=6 && call>0 then 3 else if mode=6 then 1 else mode in
  let promise=match selected with 0->Lwt.return(finish())|1->Lwt.pause()>|=finish|2->Lwt.fail(Failure"read failed")
   |3->failwith"read threw"|4->Lwt.pause()>>=fun()->T.emit(name^".reject");Lwt.fail(Failure"read rejected")|_->fst(Lwt.task())in
  pending:=(name,(fun()->promise_view promise))::!pending;promise);
 T.hook:=(fun event->if !first then
  let starts prefix=String.starts_with ~prefix event in
  let trigger=match mutation with 1|2->String.ends_with ~suffix:".finish"event|3|4->starts"find:"|5->event="sort"|6->starts"length:"|7->starts"encode:"|8->starts"fold.key:"|_->false in
  if trigger then begin first:=false;match mutation with
   |1->Option.iter(fun n->n.V.mode<-0o10601)work
   |2->List.iter(fun n->n.V.mode<-0o10700)watched
   |3->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.remove h "b"|_->())work
   |4->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.replace h "b"(V.mk(V.Chr"late")0o600)|_->())work
   |5->Option.iter(fun n->n.V.kind<-V.Builtin"sort-change")work
   |6->List.iter(fun n->n.V.mode<-0o10555)watched
   |7->Option.iter(fun s->if String.length s>0 then Bytes.set(Bytes.unsafe_of_string s)0 'x')payload
   |8->Option.iter(fun n->match n.V.kind with V.Dir h->Hashtbl.replace h "late"(V.new_file"late")|_->())work
   |_->()
  end);
 T.fault:=fault;T.inject:=(fun()->match fault_kind with 0->raise T.Fault|1->failwith"snapshot injected"|2->invalid_arg"snapshot injected"|_->raise(V.Err 2));
 let ops={A.guest_only=Workspace.guest_only;lookup=T.Observed_vfs.lookup ~follow:false ~cwd:"/";
  kind=(fun n->match n.V.kind with V.Dir h->P.Directory h|V.File _->P.File|_->P.Other);
  fold=(fun table callback before->T.Hashtbl.fold(fun name _ acc->callback name acc)table before);
  sort=T.List.sort T.String.compare;find=T.Hashtbl.find;size=T.Observed_vfs.size;read=T.Observed_vfs.read_string;
  mode=(fun n->n.V.mode);length=T.String.length;print=T.print;encode=T.encode}in
 let checked = {P.guest_only=ops.A.guest_only;lookup=ops.lookup;kind=ops.kind;fold=ops.fold;
  sort=ops.sort;find_node=ops.find;size=ops.size;read=ops.read;node_mode=ops.mode;
  data_length=ops.length;print=ops.print;encode=ops.encode} in
 let result=Lwt.with_value T.context(Some 42)(fun()->match try `Promise(if original then O.snapshot root else P.snapshot checked root)with e->`Thrown(Printexc.to_string e)with
  |`Thrown e->"throw",Error e
  |`Promise promise->let phase=promise_view promise in if cancel||mode=5 then Lwt.cancel promise;
   phase,Lwt.with_value T.context(Some 99)(fun()->observe(fun()->Lwt_main.run promise)))in
 result,List.rev !(T.events),snapshot V.root,List.map(fun n->snapshot n)watched,List.rev_map(fun(name,f)->name,f())!pending
let check ?fault ?fault_kind ?root_kind ?root ?mode ?mutation ?wide ?deep ?cycle ?odd ?declared ?payload ?cancel()=
 let old=run ?fault ?fault_kind ?root_kind ?root ?mode ?mutation ?wide ?deep ?cycle ?odd ?declared ?payload ?cancel true
 and fresh=run ?fault ?fault_kind ?root_kind ?root ?mode ?mutation ?wide ?deep ?cycle ?odd ?declared ?payload ?cancel false in
 incr checked;if old<>fresh then begin
  Printf.eprintf"Workspace snapshot mismatch #%d mode=%d mutation=%d fault=%s\n" !checked(Option.value mode~default:0)(Option.value mutation~default:0)(match fault with None->"none"|Some n->string_of_int n);
  let orv,oe,_,_,_=old and nrv,ne,_,_,_=fresh in
  let view(phase,result)=phase^":"^(match result with Ok text->"ok:"^string_of_int(String.length text)|Error e->e)in Printf.eprintf"old=%s new=%s\n"(view orv)(view nrv);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length oe)(List.length ne)in first 0 oe ne;failwith"snapshot differs"end
let public_guest_alias ()=
 List.iter(fun entry->T.reset();ignore(seed());T.read:=(fun node->V.read_string node);
  let saved=Bytes.of_string entry in
  Fun.protect ~finally:(fun()->Bytes.blit saved 0(Bytes.unsafe_of_string entry)0(Bytes.length saved))
  (fun()->Bytes.blit_string ".xx"0(Bytes.unsafe_of_string entry)0 3;
   let old=observe(fun()->Lwt_main.run(O.snapshot "/work"))and fresh=observe(fun()->Lwt_main.run(Workspace.snapshot "/work"))in
   if old<>fresh then failwith "public guest exclusion mutation changed snapshot");incr checked)Workspace.guest_only
let ()=
 for root_kind=0 to 4 do for mode=0 to 6 do for mutation=0 to 8 do check ~root_kind ~mode ~mutation()done done done;
 for mode=0 to 1 do for mutation=0 to 8 do
  let _,events,_,_,_=run ~mode ~mutation true in for fault_kind=0 to 3 do for fault=0 to List.length events do check ~fault ~fault_kind ~mode ~mutation()done done
 done done;
 List.iter(fun mode->check ~mode ~odd:true();check ~mode ~cancel:true())[0;1;2;3;4;5;6];
 List.iter(fun declared->check ~declared ~payload:"small"();check ~declared ~mode:1 ~payload:"small"())[-1;0;8*1024*1024;8*1024*1024+1;max_int];
 List.iter(fun root->check ~root())["/";"/work/.git";"/work/.jj";"relative"];
 List.iter(fun count->check ~wide:count~payload:""())[4096;4097];
 List.iter(fun deep->check ~deep ~payload:""())[200;4095;4096];check ~cycle:true();
 check ~payload:(String.make(1024*1024)'p')~mode:1~mutation:7();
 let big=String.make(8*1024*1024)'p'in
 check ~wide:6 ~payload:big();check ~wide:7 ~payload:big();check ~wide:7 ~payload:big ~mode:1();
 check ~wide:1 ~payload:(big^"x")();
 public_guest_alias();
 Printf.printf"PASS: %d workspace snapshot wire/state/live-table/mapper/fault/cancellation comparisons matched\n" !checked
