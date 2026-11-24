open Lwt.Infix
module P=Shell_path_io
module A=Shell_path_io
module Frozen=Shell_path_io_adapter
module O=Ocaml_shell_path_io_reference
let frozen (ops : (_,_,_,_,_) A.effects) =
 let values : Frozen.literal_answers = {
  null_content=ops.literals.null_content;empty_content=ops.literals.empty_content;
  directory_content=ops.literals.directory_content
 } in
 { Frozen.literals=values;cwd=ops.cwd;resolve=ops.resolve;classify=ops.classify;kind=ops.kind;
   image=ops.image;strerror=ops.strerror;read_string=ops.read_string;size=ops.size;
   truncate=ops.truncate;length=ops.length_text;bytes=ops.bytes;write_bytes=ops.write_bytes;
   parent=ops.parent;new_file=ops.new_file;add=ops.add_node;input=ops.input;stdout=ops.stdout;
   first=ops.first_byte;filter=ops.filter_paths }
let original_read ops = O.read (frozen ops)
let original_write ops = O.write (frozen ops)
let original_tee ops = O.tee (frozen ops)
let checked_write ops ~append = A.write ops append
exception Fault of int
exception Driver_failure of string
let primitive_result promise=match Lwt.state promise with
 |Lwt.Return value->Ok value
 |Lwt.Fail(Driver_failure _ as error)->raise error
 |Lwt.Fail error->Error error
 |Lwt.Sleep->raise(Driver_failure"unexpected nested primitive pending")
let context=Lwt.new_key()
let count=ref 0
let io()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()
let reset()=Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 16);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.disk:=None;Vfs.now:=(fun()->0.)
let identify registry value=
 let rec find index=function []->registry:= !registry@[value];index|other::rest->if other==value then index else find(index+1)rest in find 0 !registry
let make ~mode ~fault ~fault_kind ~mutation fixture=
 reset();let io=io()in let nodes=ref[]and tables=ref[]and bytes=ref[]in
 let rec register node=if not(List.exists((==)node)!nodes)then(nodes:=node::!nodes;match node.Vfs.kind with Vfs.Dir table->ignore(identify tables table);Hashtbl.iter(fun _ child->register child)table|_->())in
 let file=Vfs.new_file"old"in Vfs.install"/file"file;Vfs.install"/alias"file;
 let dir=Vfs.mkdir_p"/dir"in ignore(Vfs.mkdir_p"/next");Vfs.install"/next/file"(Vfs.new_file"next");
 Vfs.install"/builtin"(Vfs.mk(Vfs.Builtin"echo")0o755);Vfs.install"/null"(Vfs.mk(Vfs.Chr"null")0o666);Vfs.install"/tty"(Vfs.mk(Vfs.Chr"tty")0o666);
 Vfs.install"/link"(Vfs.mk(Vfs.Symlink"/file")0o777);Vfs.install"/broken"(Vfs.mk(Vfs.Symlink"/missing")0o777);
 Vfs.install"/disk"(Vfs.mk(Vfs.File{data=Vfs.Disk{off=17;size=31}})0o640);
 if fixture mod 4=1 then file.Vfs.kind<-Vfs.File{data=Vfs.Mem{b=Bytes.of_string"abc";size=(-1)}};
 if fixture mod 4=2 then file.Vfs.kind<-Vfs.File{data=Vfs.Disk{off=0;size=max_int}};
 if fixture mod 4=3 then file.Vfs.kind<-Vfs.Builtin"printf";
 register Vfs.root;
 let events=ref[]and pending=Queue.create()and remaining=ref fault and out=Buffer.create 64 in
 let fault_value()=match fault_kind mod 4 with 0->Vfs.Err 5|1->Failure"primitive failure"|2->Invalid_argument"primitive failure"|_->Fault 17 in
 let log event=events:=(event,Lwt.get context)::!events;match !remaining with None->()|Some 0->raise(fault_value())|Some n->remaining:=Some(n-1)in
 let after event=if fault_kind>=4 then log(event^":written")in
 let mutate event=
  if mutation=1&&event="resolve"then io.Shell.state<-Shell_state.with_cwd io.state"/next";
  if mutation=2&&event="truncate"then file.kind<-Vfs.File{data=Vfs.Mem{b=Bytes.of_string"replacement";size=11}};
  if mutation=3&&event="input"then io.Shell.state<-Shell_state.with_cwd io.state"/next";
  if mutation=4&&event="write"then io.Shell.state<-Shell_state.with_cwd io.state"/next";
  if mutation=5&&event="kind"then file.kind<-Vfs.Dir(Hashtbl.create 1)
 in
 let async event body=
  log event;
  let run()=let value=body()in after event;value in
  match mode with
  |0->run()
  |2->Lwt.fail(Fault 2)
  |3->raise(Fault 3)
  |_->let promise,wake=Lwt.task()in
   if mode<>5 then Queue.add(fun()->
    if mode=4 then Lwt.wakeup_exn wake(Fault 4)else try match primitive_result(run())with
    |Ok result->Lwt.wakeup wake result|Error error->Lwt.wakeup_exn wake error
    with Driver_failure _ as error->raise error|error->if Lwt.is_sleeping promise then Lwt.wakeup_exn wake error else raise error)pending;
   promise in
 let base=Shell.path_io_native and payload=Bytes.to_string(Bytes.of_string"payload\000data")in
 let effects={base with A.cwd=(fun io->log("cwd:"^io.Shell.state.Shell_state.state_cwd);io.state.Shell_state.state_cwd);
  resolve=(fun cwd path->log("resolve:"^cwd^":"^String.escaped path);match base.A.resolve cwd path with node->mutate"resolve";node|exception error->mutate"resolve";raise error);
  kind=(fun node->log("kind:"^string_of_int node.Vfs.ino);let kind=base.A.kind node in mutate"kind";kind);
  image=(fun name->log("image:"^name);base.A.image name);strerror=(fun code->log("strerror:"^string_of_int code);base.A.strerror code);
  read_string=(fun node->async("read:"^string_of_int node.Vfs.ino)(fun()->base.A.read_string node));
  size=(fun node->log("size:"^string_of_int node.Vfs.ino);base.A.size node);
  truncate=(fun node amount->async("truncate:"^string_of_int node.Vfs.ino^":"^string_of_int amount)(fun()->let result=base.A.truncate node amount in mutate"truncate";result));
  length_text=(fun text->log("length:"^string_of_bool(text==payload));if mutation=6 then Bytes.set(Bytes.unsafe_of_string text)0 'X';String.length text);
  bytes=(fun text->log("bytes:"^String.escaped text^":"^string_of_bool(text==payload));let value=Bytes.of_string text in ignore(identify bytes value);after"bytes";value);
  write_bytes=(fun node position data offset length->async(Printf.sprintf"write:%d:%d:%d:%d:%d"node.Vfs.ino position(identify bytes data)offset length)(fun()->let result=base.A.write_bytes node position data offset length in mutate"write";result));
  parent=(fun cwd path->log("parent:"^cwd^":"^path);base.A.parent cwd path);
  new_file=(fun text->log("new-file:"^String.escaped text);let node=base.A.new_file text in register node;after"new-file";node);
  add_node=(fun directory name node->log(Printf.sprintf"add:%d:%s:%d"directory.Vfs.ino name node.Vfs.ino);base.A.add_node directory name node;after"add");
  input=(fun input->async"input"(fun()->mutate"input";input()));
  stdout=(fun _ text->async("stdout:"^String.escaped text^":"^string_of_bool(text==payload))(fun()->Buffer.add_string out text;Lwt.return_unit));
  first_byte=(fun text->log("first:"^String.escaped text);text.[0]);
 }in
 let output={Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let snapshot value initial=
  List.iter register !nodes;register Vfs.root;
  let shape node=node.Vfs.ino,node.mode,node.nlink,Int64.bits_of_float node.mtime,(match node.kind with
   |Vfs.Dir table->`Dir(identify tables table)|Vfs.File{data=Vfs.Mem{b;size}}->`Mem(Bytes.to_string b,size)
   |Vfs.File{data=Vfs.Disk{off;size}}->`Disk(off,size)|Vfs.Symlink name->`Link name|Vfs.Chr name->`Chr name|Vfs.Builtin name->`Builtin name)in
  value,initial,List.rev !events,io.Shell.state.Shell_state.state_cwd,Buffer.contents out,
  List.sort compare(List.map shape !nodes),List.map(fun table->List.sort compare(List.of_seq(Hashtbl.to_seq table)|>List.map(fun(name,node)->name,node.Vfs.ino)))!tables,List.map Bytes.to_string !bytes
 in effects,io,output,payload,pending,snapshot
let state promise=match Lwt.state promise with
 |Lwt.Return value->`Return value|Lwt.Fail(Driver_failure _ as error)->raise error
 |Lwt.Fail error->`Fail(Printexc.to_string error)|Lwt.Sleep->`Sleep
let drive mode pending promise=
 while Lwt.is_sleeping promise&&not(Queue.is_empty pending)do Lwt.with_value context(Some"resume")(Queue.take pending)done;
 if Lwt.is_sleeping promise then
  if mode=5 then begin
   Lwt.with_value context(Some"cancel")(fun()->Lwt.cancel promise);
   if Lwt.is_sleeping promise then raise(Driver_failure"explicit pending witness did not cancel")
  end else raise(Driver_failure"unscripted program pending")
let run ?(frozen_adapter=false) original operation args ~mode ~fault ~fault_kind ~mutation fixture=
 let effects,io,output,payload,pending,snapshot=make~mode~fault~fault_kind~mutation fixture in
 let reader = if frozen_adapter then (fun ops -> Frozen.read (frozen ops))
   else if original then original_read else A.read in
 let writer = if frozen_adapter then (fun ops -> Frozen.write (frozen ops))
   else if original then original_write else checked_write in
 let tee = if frozen_adapter then (fun ops -> Frozen.tee (frozen ops))
   else if original then original_tee else A.tee in
 let call()=match operation,args with
 |0,path::_->reader effects io path>|=fun result->`Read result
 |1,path::_->writer effects~append:false io path payload>|=fun()->`Write
 |2,path::_->writer effects~append:true io path payload>|=fun()->`Write
 |_->tee effects io output args(fun()->Lwt.return payload)>|=fun code->`Tee code in
 let initial=ref `Sleep in
 let outcome=try let promise=Lwt.with_value context(Some"initial")call in initial:=state promise;
  drive mode pending promise;
  state promise with Driver_failure _ as error->raise error|error->`Throw(Printexc.to_string error)in snapshot outcome !initial
let check ?(mode=0)?fault?(fault_kind=0)?(mutation=0)?(fixture=0)operation args=
 incr count;let old=run true operation args~mode~fault~fault_kind~mutation fixture and fresh=run false operation args~mode~fault~fault_kind~mutation fixture in
 if old<>fresh then failwith(Printf.sprintf"path IO mismatch #%d op=%d args=%s mode=%d fault=%s fk=%d mut=%d fixture=%d\nold=%s\nnew=%s"!count operation(String.concat","args)mode(match fault with None->"none"|Some n->string_of_int n)fault_kind mutation fixture(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let live slot=Gc.full_major();Gc.full_major();Weak.check slot 0
let read_parked=ref(Lwt.return"")and truncate_parked=ref Lwt.return_unit and write_parked=ref(Lwt.return 0)
let passed_bytes=ref(Weak.create 1)
let lifetime_effects={Shell.path_io_native with
 A.read_string=(fun _-> !read_parked);truncate=(fun _ _-> !truncate_parked);
 write_bytes=(fun _ _ bytes _ _->passed_bytes:=weak bytes;!write_parked)}
let helper_lifetimes original cancel=
 reset();let parked,wake=Lwt.task()in read_parked:=parked;
 let prepare_read()=
  let io=io()and path=Bytes.to_string(Bytes.of_string"/file")and node=Vfs.new_file"contents"in Vfs.install path node;
  let slots=weak io,weak path,weak node in
  let promise=(if original then original_read else A.read)lifetime_effects io path in
  Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 1);slots,promise in
 let (wi,wp,wn),promise=prepare_read()in let pending=live wi,live wp,live wn in
 if cancel then Lwt.cancel promise else Lwt.wakeup wake"answer";
 read_parked:=Lwt.return"";
 let settled=live wi,live wp,live wn in
 if pending<>(false,false,false)||settled<>(false,false,false)then failwith"read retained io/path/node beyond primitive invocation";
 let result=state promise in
 let parked,truncate_wake=Lwt.task()and written,write_wake=Lwt.task()in truncate_parked:=parked;write_parked:=written;
 let prepare_write()=
  let io=io()and path=Bytes.to_string(Bytes.of_string"/file")and text=Bytes.to_string(Bytes.make 1024 'x')and node=Vfs.new_file"old"in Vfs.install path node;
  let slots=weak io,weak path,weak node,weak text in
  let promise=(if original then original_write else checked_write)lifetime_effects~append:false io path text in
  Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 1);slots,promise in
 let (wi,wp,wn,wt),promise=prepare_write()in
 let first=live wi,live wp,live wn,live wt in
 if first<>(false,false,true,true)then failwith"write truncate phase lost raw native lifetime sensitivity";
 if cancel then Lwt.cancel promise else Lwt.wakeup truncate_wake();
 truncate_parked:=Lwt.return_unit;
 let second=live wi,live wp,live wn,live wt,live !passed_bytes in
 if second<>(false,false,false,false,false)then failwith"write retained io/path/node/text/bytes after storage invocation";
 if not cancel then Lwt.wakeup write_wake min_int;write_parked:=Lwt.return 0;
 pending,settled,result,first,second,state promise
let[@inline never] tick pending=(Queue.take pending)()
let tee_lifetimes actual cancel_stage=
 reset();Shell.consumable:=[];Vfs.install"/file"(Vfs.new_file"old");
 let prepare()=
  let io=io()and pending=Queue.create()in
  let args=List.map(fun text->Bytes.to_string(Bytes.of_string text))["-a";"/file"]in
  let payload=Bytes.to_string(Bytes.make 2048 'x')and token=ref 42 and peer=ref 43 in
  let input,wake=Lwt.task()in Queue.add(fun()->Lwt.wakeup wake payload)pending;
  let provider()=ignore(Sys.opaque_identity !token);input in
  let output={Shell.o=(fun _->let promise,wake=Lwt.task()in Queue.add(fun()->Lwt.wakeup wake())pending;promise);
   e=(fun _->ignore(Sys.opaque_identity !peer);Lwt.return_unit)}in
  let slots=weak io,weak args,weak provider,weak output,weak peer in
  let promise=if actual then Shell.command io("tee"::args)~stdin:provider output else O.raw_tee io output args provider in
  slots,promise,pending in
 let (wi,wa,wp,wo,we),promise,pending=prepare()in
 let first=live wi,live wa,live wp,live wo,live we in
 if first<>(true,true,false,true,true)then failwith"tee input phase lost raw native lifetime sensitivity";
 if cancel_stage=1 then(Lwt.cancel promise;Queue.clear pending)else tick pending;
 let second=live wi,live wa,live wp,live wo,live we in
 if second<>(false,false,false,false,false)then failwith"tee retained capabilities after final output invocation";
 if cancel_stage=2 then(Lwt.cancel promise;Queue.clear pending)else if cancel_stage=0 then tick pending;
 first,second,state promise,(live wi,live wa,live wp,live wo,live we)
let lifetimes()=
 List.iter(fun cancel->let old=helper_lifetimes true cancel and fresh=helper_lifetimes false cancel in if old<>fresh then failwith"path helper primitive-phase lifetimes differ")[false;true];
 List.iter(fun stage->let old=tee_lifetimes false stage and fresh=tee_lifetimes true stage in if old<>fresh then failwith"raw/public tee IO/argv/provider/output/peer lifetimes differ")[0;1;2];
 Printf.printf"path IO: helper primitive-phase and raw/actual public tee IO/argv/provider/output/peer settle/cancel lifetimes passed\n%!"
let numeric_edges()=
 List.iter(fun edge->
  let invoke original=
   let node=Vfs.new_file""and seen=ref None in
   let effects={Shell.path_io_native with A.resolve=(fun _ _->node);size=(fun _->edge);
    write_bytes=(fun given position bytes offset length->if given!=node then failwith"numeric write changed node identity";seen:=Some(position,Bytes.to_string bytes,offset,length);Lwt.return min_int)}in
   let promise=(if original then original_write else checked_write)effects~append:true(io())"path""data"in state promise,!seen in
  let old=invoke true and fresh=invoke false in
  if old<>fresh||old<>(`Return(),Some(edge,"data",0,4))then failwith"native append position/result boundaries changed";
  let invoke original=
   let effects={Shell.path_io_native with A.resolve=(fun _ _->raise(Vfs.Err edge));strerror=string_of_int}in
   state((if original then original_read else A.read)effects(io())"missing")in
  if invoke true<>invoke false then failwith"native errno boundary changed"
 )[min_int;max_int;(-1);0;1]
let driver_canaries()=
 let expect body message=let escaped=try ignore(body());false with Driver_failure _->true in if not escaped then failwith message in
 expect(fun()->primitive_result(fst(Lwt.task())))"nested primitive sleep was converted into a program outcome";
 expect(fun()->primitive_result(Lwt.fail(Driver_failure"canary")))"nested driver failure was converted into a program outcome";
 expect(fun()->state(Lwt.fail(Driver_failure"canary")))"failed-promise driver guard was observed as a program failure";
 expect(fun()->drive 0(Queue.create())(fst(Lwt.task())))"unexpected program sleep was silently cancelled";
 let pending=Queue.create()in Queue.add(fun()->raise(Driver_failure"queued canary"))pending;
 expect(fun()->drive 1 pending(fst(Lwt.task())))"queued driver guard was observed as a program failure";
 let promise,_=Lwt.task()in drive 5(Queue.create())promise;
 (match Lwt.state promise with Lwt.Fail Lwt.Canceled->()|_->failwith"intentional pending witness was not cancelled")
let collector_allocation()=
 let path=Bytes.to_string(Bytes.of_string"accepted-path")in let arguments=List.init 1000000(fun _->path)in
 let measure collect=
  Gc.full_major();let before=Gc.allocated_bytes()in let names=collect arguments in let allocated=Gc.allocated_bytes()-.before in
  if List.length names<>1000000||not(List.for_all(fun name->name==path)names)then failwith"tee accepted collector changed path aliases/order";
  ignore(Sys.opaque_identity names);allocated in
 let old=measure(List.filter(fun text->text<>""&&text.[0]<>'-'))in
 let current=measure(P.tee_paths(fun text->text.[0])List.filter)in
 if current>old+.65536. then failwith"tee accepted paths allocated a second list spine";
 Printf.printf"tee accepted collector: 1M paths old=%.0f Source=%.0f bytes\n%!"old current
let aliases()=
 numeric_edges();driver_canaries();collector_allocation();
 let image=Bytes.to_string(Bytes.of_string"image")and contents=Bytes.to_string(Bytes.of_string"contents")in
 reset();let builtin=Vfs.mk(Vfs.Builtin"name")0o755 and file=Vfs.new_file"file"in
 List.iter(fun original->
  let effects={Shell.path_io_native with A.image=(fun _->image);read_string=(fun _->Lwt.return contents);resolve=(fun _ name->if name="image"then builtin else file)}in
  List.iter(fun(name,expected)->match Lwt.state((if original then original_read else A.read)effects(io())name)with Lwt.Return(Ok text)when text==expected->()|_->failwith"path read copied result string")["image",image;"file",contents]
 )[true;false];
 List.iter(fun path->
  reset();Vfs.install"/file"(Vfs.new_file"");Vfs.install"/builtin"(Vfs.mk(Vfs.Builtin"echo")0o755);Vfs.install"/null"(Vfs.mk(Vfs.Chr"null")0o666);Vfs.install"/tty"(Vfs.mk(Vfs.Chr"tty")0o666);ignore(Vfs.mkdir_p"/dir");
  let shared engine=let get()=match Lwt.state(engine(io())path)with Lwt.Return result->result|_->failwith"constant read failed"in let first=get()and second=get()in first==second in
  let old=shared O.raw_read and fresh=shared Shell.read_path in if old<>fresh then failwith("read literal result sharing changed for "^path)
 )["/null";"/tty";"/dir";"/file";"/builtin";"/missing"];
 let cross_branch engine=
  reset();Vfs.install"/null"(Vfs.mk(Vfs.Chr"null")0o666);Vfs.install"/tty"(Vfs.mk(Vfs.Chr"tty")0o666);Vfs.install"/empty"(Vfs.new_file"");ignore(Vfs.mkdir_p"/dir");
  let get name=match Lwt.state(engine(io())name)with Lwt.Return result->result|_->failwith"literal branch read failed"in
  let null=get"/null"and tty=get"/tty"and empty=get"/empty"and directory=get"/dir"in
  null==get"/null",tty==get"/tty",null==tty,null==empty,empty==get"/empty",directory==get"/dir"in
 let old=cross_branch O.raw_read and fresh=cross_branch Shell.read_path in
 if old<>fresh then failwith"read null/other-character/dynamic/directory wrapper sites changed";
 (match old,Sys.backend_type with
 |(true,true,true,false,false,true),Sys.Native->()
 |(true,true,false,false,false,true),Sys.Bytecode->()
 |_,Sys.Other _->()
 |_->failwith"literal constructor-site identity fixture lost sensitivity");
 let cross_closed engine(channel:Shell.channel)=
  reset();Vfs.install"/null"(Vfs.mk(Vfs.Chr"null")0o666);Vfs.install"/tty"(Vfs.mk(Vfs.Chr"tty")0o666);
  let get name=match Lwt.state(engine(io())name)with Lwt.Return(Ok text)->text|_->failwith"cross-channel read failed"in
  let closed=match Lwt.state(channel.input 0)with Lwt.Return text->text|_->failwith"closed input failed"in
  get"/null"==closed,get"/tty"==closed in
 let old=cross_closed O.raw_read O.raw_closed_channel and fresh=cross_closed Shell.read_path Shell.closed_channel in
 if old<>fresh then failwith"read literal payload lost same-unit closed-channel sharing";
 (match old,Sys.backend_type with (true,true),Sys.Native|(false,false),Sys.Bytecode|_,Sys.Other _->()|_->failwith"cross-channel literal fixture lost sensitivity");
 let first=Bytes.to_string(Bytes.of_string"path")in
 (match P.tee_paths(fun text->text.[0])List.filter["";"-a";first]with[found]when found==first->()|_->failwith"tee rebuilt path string");
 List.iter(fun original->
  reset();let io=io()and supplied=Bytes.to_string(Bytes.make 2048 'x')in
  let output={Shell.o=(fun text->if text!=supplied then failwith"tee copied original input string";Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  let promise=if original then O.raw_tee io output[](fun()->Lwt.return supplied)else Shell.command io["tee"]~stdin:(fun()->Lwt.return supplied)output in
  if state promise<>`Return 0 then failwith"tee public alias test failed"
 )[true;false]
let heap amount=
 let text=String.make amount 'x'in
 let invoke original=
  reset();Vfs.install"/file"(Vfs.new_file"");let io=io()in
  Gc.full_major();let before=Gc.allocated_bytes()in
  let promise=if original then O.raw_write io"/file"text else Shell.write_path io"/file"text in
  if state promise<>`Return()then failwith"heap write did not finish";
  Gc.allocated_bytes()-.before in
 let old=invoke true and fresh=invoke false in
 if fresh>old+.1048576. then failwith"path write introduced byte materialization";
 Printf.printf"path IO write heap: bytes=%d old=%.0f Source=%.0f\n%!"amount old fresh;
 List.iter(fun original->
  reset();let io=io()and seen=ref false in let output={Shell.o=(fun data->if data!=text then failwith"heap tee copied input";seen:=true;Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  Gc.full_major();let before=Gc.allocated_bytes()in
  let promise=if original then O.raw_tee io output[](fun()->Lwt.return text)else Shell.command io["tee"]~stdin:(fun()->Lwt.return text)output in
  let allocated=Gc.allocated_bytes()-.before in
  if state promise<>`Return 0||not !seen||allocated>1048576. then failwith"tee traversed/copied large input";
  Printf.printf"tee %s heap: bytes=%d allocated=%.0f\n%!"(if original then"old"else"Source")amount allocated
 )[true;false]
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--heap"then(heap(int_of_string Sys.argv.(2));exit 0)
let ()=if Array.length Sys.argv=2&&Sys.argv.(1)="--lifetimes"then(lifetimes();aliases();exit 0)
let ()=
 lifetimes();aliases();
 let paths=["/file";"/alias";"/dir";"/builtin";"/null";"/tty";"/link";"/broken";"/disk";"/missing";"/none/file";"file";"";"/file/child"]in
 for operation=0 to 2 do List.iter(fun path->for fixture=0 to 3 do for mutation=0 to 6 do check~fixture~mutation operation[path]done done;
  for mode=0 to 5 do for fault_kind=0 to 7 do for fault=0 to 16 do check~mode~fault_kind~fault operation[path]done done done)paths done;
 let tees=[[];["/file"];["-a";"/file"];["--append";"/file";"/alias"];["";"-";"--"];["/missing";"/file"];["/null";"/tty"];["/none/file"];["file";"file"];["/file";"/missing";"/dir"]]in
 List.iter(fun args->for mutation=0 to 6 do check~mutation 3 args done;for mode=0 to 5 do for fault_kind=0 to 7 do for fault=0 to 34 do check~mode~fault_kind~fault 3 args done done done)tees;
 let random=Random.State.make[|44;820;901|]and atoms=Array.of_list(paths@["-a";"--append";"-";"--";"-z";"\000";"\255name\n"])in
 for _=1 to 3000 do let args=List.init(Random.State.int random 9)(fun _->atoms.(Random.State.int random(Array.length atoms)))in
  check~mode:(Random.State.int random 6)~mutation:(Random.State.int random 7)~fixture:(Random.State.int random 4)3 args done;
 let args=List.init 200000(fun _->"--ignored")in
 List.iter(fun original->reset();let output={Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  let promise=if original then O.raw_tee(io())output args Cmd.no_input else Shell.command(io())("tee"::args)~stdin:Cmd.no_input output in
  if state promise<>`Return 0 then failwith"tee large argument scan failed"
 )[true;false];
 Printf.printf"path IO: %d values/errors/state/effect/async/fault/mutation comparisons plus 200k arguments passed\n%!"!count

let () =
 let compared = ref 0 in
 List.iter (fun (operation,args) ->
  for mode=0 to 5 do
   for fault_kind=0 to 7 do
    for attempt=0 to 24 do
     let fault = if attempt = 24 then None else Some attempt in
     let observe frozen_adapter =
      run ~frozen_adapter false operation args ~mode ~fault ~fault_kind ~mutation:3 0
     in
     if observe true <> observe false then failwith "byte-exact path I/O adapter trace changed";
     incr compared
    done
   done
  done
 ) [0,["/file"];1,["/file"];2,["/missing"];3,["/file";"/missing";"/alias"]];
 Printf.printf "path IO: %d frozen adapter diagnostics, write and async traces passed\n%!" !compared
