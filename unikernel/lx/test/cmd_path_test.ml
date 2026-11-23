open Lwt.Infix
module O=Ocaml_cmd_path_reference
module A=Cmd_path_adapter
module P=Cmd_path
module V=Vfs
let checked=ref 0
let context=Lwt.new_key()
let outcome f=try Ok(f())with e->Error(Printexc.to_string e)
let phase cancel f=match try `Promise(f())with e->`Throw(Printexc.to_string e)with
|`Throw error->"throw",Error error
|`Promise promise->
 let initial=match Lwt.state promise with Lwt.Sleep->"sleep"|Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e in
 if cancel then Lwt.cancel promise;
 initial,outcome(fun()->Lwt_main.run promise)
let ctx stdin={Cmd.cwd="/work";env=["k","v"];stdin;out=(fun _->Lwt.return_unit);err=(fun _->Lwt.return_unit);piped=false;
 run=(fun _ ~stdin:_ ~out:_->Lwt.return 0)}
let kind_text node=match node.V.kind with V.Chr n->"chr:"^n|V.Dir _->"dir"|V.Builtin n->"builtin:"^n|V.Symlink n->"link:"^n
 |V.File{data=V.Mem{b;size}}->"file:"^Bytes.sub_string b 0 size|V.File{data=V.Disk{size;_}}->"disk:"^string_of_int size
let classify=A.kind
let run original write append path data mode fault error_code fault_kind mutate=
 V.next_ino:=1;V.now:=(fun()->42.);
 let nodes=Hashtbl.create 8 in
 List.iter(fun(path,kind)->Hashtbl.add nodes path(V.mk kind 0o644))
  ["/null",V.Chr"null";"/chr",V.Chr"zero";"/dir",V.Dir(Hashtbl.create 2);"/bin",V.Builtin data;
   "/file",V.File{data=V.Mem{b=Bytes.of_string"original";size=8}};"/link",V.Symlink"target"];
 let parent=V.mk(V.Dir(Hashtbl.create 4))0o755 in
 let trace=ref[]and count=ref 0 in
 let log name=
  trace:=(Printf.sprintf"%d:%s"(Option.value ~default:(-1)(Lwt.get context))name)::!trace;
  let n= !count in incr count;n in
 let fail()=match fault_kind with 0->V.Err error_code|1->Failure"path injected"|2->Invalid_argument"path injected"|_->Lwt.Canceled in
 let sync name work=let n=log name in if n=fault then raise(fail())else work()in
 let async name work=
  let n=log name in
  let finish()=if mutate then begin
    match Hashtbl.find_opt nodes"/file"with Some node->node.mode<-node.mode lxor 1|_->()end;
   trace:=(Printf.sprintf"%d:finish:%s"(Option.value ~default:(-1)(Lwt.get context))name)::!trace;work()in
  if n<>fault then Lwt.return(finish())else match mode with
  |0->Lwt.return(finish())|1->raise(fail())|2->Lwt.fail(fail())
  |3->Lwt.pause()>|=finish|4->Lwt.pause()>>=fun()->Lwt.fail(fail())
  |_->let promise,_=Lwt.task()in Lwt.on_cancel promise(fun()->trace:=("cancel:"^name)::!trace);promise in
 let ops:O.operations={
  resolve=(fun ~cwd p->sync("resolve:"^cwd^":"^p)(fun()->match Hashtbl.find_opt nodes p with Some node->node,p|None->raise(V.Err error_code)));
  parent=(fun ~cwd p->sync("parent:"^cwd^":"^p)(fun()->if p="/bad"then raise(V.Err 20)else parent,"created"));
  size=(fun n->sync("size:"^kind_text n)(fun()->V.size n));
  read_string=(fun n->async("read:"^kind_text n)(fun()->match n.kind with V.File{data=V.Mem{b;size}}->Bytes.sub_string b 0 size|_->raise(V.Err 21)));
  truncate=(fun n length->async(Printf.sprintf"truncate:%s:%d"(kind_text n)length)(fun()->match n.kind with
   |V.File{data=V.Mem m}->m.size<-length|_->raise(V.Err 21)));
  write_bytes=(fun n position bytes offset length->async(Printf.sprintf"write:%s:%d:%d:%d:%s"(kind_text n)position offset length(Bytes.to_string bytes))(fun()->
   match n.kind with V.File{data=V.Mem m}->
    let capacity=max m.size(position+length)in let b=Bytes.make capacity '\000'in Bytes.blit m.b 0 b 0 m.size;
    Bytes.blit bytes offset b position length;m.b<-b;m.size<-capacity;length
   |_->raise(V.Err 21)));
  new_file=(fun text->sync("new:"^text)(fun()->V.new_file text));
  add=(fun dir name node->sync("add:"^name^":"^kind_text node)(fun()->V.add dir name node));
 }in O.effects:=Some ops;
 let ctx=ctx(fun()->async"stdin"(fun()->data))in
 let rops:V.node A.read_operations={resolve=(fun p->fst(ops.resolve ~cwd:ctx.cwd p));kind=classify;read=ops.read_string;stdin=ctx.stdin}in
 let wops:V.node A.write_operations={resolve=(fun p->fst(ops.resolve ~cwd:ctx.cwd p));kind=classify;size=ops.size;truncate=ops.truncate;write=ops.write_bytes;
  parent=ops.parent ~cwd:ctx.cwd;new_file=ops.new_file;add=ops.add}in
 let result=Lwt.with_value context(Some 17)(fun()->
  if write then `Write(phase(mode=5)(fun()->if original then O.write_path ~append ctx path data else A.write_with ~append wops path data))
  else `Read(phase(mode=5)(fun()->if original then O.read_path ctx path else A.read_with rops path)))in
 result,List.rev !trace,
 List.sort compare(Hashtbl.fold(fun path node acc->(path,kind_text node,node.mode)::acc)nodes[]),
 List.sort compare(Hashtbl.fold(fun name node acc->(name,kind_text node)::acc)(V.entries parent)[])
let check ?(data="data\000\255") ?(mode=0) ?(fault=(-1)) ?(code=2) ?(kind=0) ?(mutate=false) write append path=
 let old=run true write append path data mode fault code kind mutate and fresh=run false write append path data mode fault code kind mutate in
 incr checked;if old<>fresh then failwith(Printf.sprintf"Cmd path mismatch #%d write=%b append=%b path=%S mode=%d fault=%d code=%d kind=%d" !checked write append path mode fault code kind)

let baseline:O.operations={resolve=(fun ~cwd:_ _->raise(V.Err 2));read_string=(fun _->Lwt.return"");size=V.size;
 truncate=(fun _ _->Lwt.return_unit);write_bytes=(fun _ _ _ _ length->Lwt.return length);
 parent=(fun ~cwd:_ _->raise(V.Err 2));new_file=(fun text->V.new_file text);add=V.add}
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);handle
let[@inline never] retained original stage=
 let marker=Bytes.make(1024*1024)'c'and payload=Bytes.make(1024*1024)'p'in
 let cwd=Bytes.unsafe_to_string marker and data=Bytes.unsafe_to_string payload in
 let node=V.new_file"old"in let wc=weak marker and wn=weak node and wd=weak payload in
 let read_p,read_w=Lwt.task()and truncate_p,truncate_w=Lwt.task()and write_p,write_w=Lwt.task()in
 let ops={baseline with resolve=(fun ~cwd:_ _->node,"/file");
  read_string=(fun _->read_p);truncate=(fun _ _->if stage="truncate"then truncate_p else Lwt.return_unit);
  write_bytes=(fun _ _ _ _ length->if stage="write"then write_p else Lwt.return length)}in
 O.effects:=Some ops;
 let stdin=if stage="stdin"then(fun()->read_p)else(fun()->Lwt.return(string_of_int(Bytes.length marker)))in
 let ctx={Cmd.cwd;env=["large",cwd];out=(fun _->ignore(Bytes.length marker);Lwt.return_unit);
  err=(fun _->ignore(Bytes.length marker);Lwt.return_unit);stdin;piped=false;
  run=(fun _ ~stdin:_ ~out:_->Lwt.return(Bytes.length marker))}in
 let pending,wake=if stage="read"||stage="stdin"then
  let path=if stage="stdin"then"-"else"/file"in
  let mapped=if original then O.read_path ctx path else if stage="stdin"then Cmd.read_path ctx path else
   A.read_with{resolve=(fun p->fst(ops.resolve ~cwd p));kind=classify;read=ops.read_string;stdin=ctx.stdin}path in
  (mapped>|=fun _->()),(fun()->Lwt.wakeup read_w"done")
 else
  let mapped=if original then O.write_path ctx"/file"data else
   A.write_with{resolve=(fun p->fst(ops.resolve ~cwd p));kind=classify;size=ops.size;truncate=ops.truncate;write=ops.write_bytes;
    parent=ops.parent ~cwd;new_file=ops.new_file;add=ops.add}"/file"data in
  (mapped>|=fun _->()),(if stage="truncate"then(fun()->Lwt.wakeup truncate_w())else(fun()->Lwt.wakeup write_w 1))in
 O.effects:=Some baseline;
 wc,wn,wd,pending,wake
let gc_regressions ()=
 List.iter(fun stage->
  let oc,on,od,op,ow=retained true stage and nc,nn,nd,np,nw=retained false stage in
  Gc.full_major();Gc.full_major();
  if Weak.check oc 0||Weak.check nc 0 then failwith("pending "^stage^" retains unrelated context");
  let need=stage="truncate"in
  if Weak.check on 0<>need||Weak.check nn 0<>need then failwith("pending "^stage^" node lifetime changed");
  if Weak.check od 0<>need||Weak.check nd 0<>need then failwith("pending "^stage^" data lifetime changed");
  if not(Lwt.is_sleeping op&&Lwt.is_sleeping np)then failwith"GC fixture resolved early";
  ow();nw();Lwt_main.run op;Lwt_main.run np;Gc.full_major();Gc.full_major();
  if Weak.check on 0||Weak.check nn 0||Weak.check od 0||Weak.check nd 0 then failwith("completed "^stage^" retains node/data");
  incr checked)["stdin";"read";"truncate";"write"]
let real:O.operations={resolve=(fun ~cwd path->V.resolve ~cwd path);read_string=V.read_string;size=V.size;truncate=V.truncate;
 write_bytes=V.write_bytes;parent=V.parent;new_file=(fun text->V.new_file text);add=V.add}
let production_regressions ()=
 let reset()=V.next_ino:=1;V.root.kind<-V.Dir(Hashtbl.create 8);V.now:=(fun()->17.);
  ignore(V.mkdir_p"/work/dir");V.write_file"/work/file""old";
  V.install"/work/builtin"(V.mk(V.Builtin"echo")0o755);
  V.install"/work/null"(V.mk(V.Chr"null")0o666);
  V.install"/work/link"(V.mk(V.Symlink"file")0o777)in
 List.iter(fun path->List.iter(fun append->
  let execute original=
   reset();O.effects:=Some real;let c=ctx(fun()->Lwt.return"stdin")in
   let a=phase false(fun()->if original then O.read_path c path else Cmd.read_path c path)in
   let b=phase false(fun()->if original then O.write_path ~append c path"new"else Cmd.write_path ~append c path"new")in
   let after=phase false(fun()->if original then O.read_path c path else Cmd.read_path c path)in
   a,b,after in
  if execute true<>execute false then failwith"production VFS path wrapper changed";incr checked
 )[false;true])["-";"file";"link";"dir";"builtin";"null";"missing";"absent/missing";"/work/file"];
 (* Successful mapped reads forward the exact returned string. *)
 let raw=Bytes.to_string(Bytes.of_string"identity")in
 let c=ctx(fun()->Lwt.return raw)in
 let check promise=match Lwt_main.run promise with Ok text when text==raw->()|_->failwith"read string identity changed"in
 check(O.read_path c"-");check(Cmd.read_path c"-");
 let node=V.new_file"unused"in
 let ops={real with resolve=(fun ~cwd:_ _->node,"file");read_string=(fun _->Lwt.return raw)}in
 O.effects:=Some ops;check(O.read_path c"file");
 check(A.read_with{resolve=(fun _->node);kind=classify;read=ops.read_string;stdin=c.stdin}"file");incr checked
let ()=
 List.iter(fun write->List.iter(fun append->List.iter(fun path->
  check write append path;
  for mode=0 to 5 do for fault=0 to 7 do for kind=0 to 3 do
   check ~mode ~fault ~kind ~mutate:true write append path
  done done done
 )["-";"/null";"/chr";"/dir";"/bin";"/file";"/link";"/missing";"/bad"])[false;true])[false;true];
 List.iter(fun code->check ~code false false"/missing";check ~code true false"/missing";
  if O.strerror code<>Cmd.strerror code then failwith"errno text changed";incr checked)
 [min_int;-999;-1;0;1;2;13;17;20;21;22;39;40;41;65536;max_int];
 for byte=0 to 255 do let data=String.make 1(Char.chr byte)in
  check ~data false false"/bin";check ~data true false"/missing";
  if O.builtin_image data<>Cmd.builtin_image data then failwith"builtin image bytes changed";incr checked
 done;
 let rng=Random.State.make[|1729;0x50415448|]in
 for _=1 to 10000 do
  let data=String.init(Random.State.int rng 100)(fun _->Char.chr(Random.State.int rng 256))in
  let code=Random.State.bits rng in
  if O.strerror code<>Cmd.strerror code||O.builtin_image data<>Cmd.builtin_image data then failwith"helper mismatch";
  incr checked
 done;
 gc_regressions();production_regressions();
 Printf.printf"PASS: %d Cmd path result/state/effect/fault/promise-phase/helper and Weak/GC lifetime comparisons matched\n" !checked
