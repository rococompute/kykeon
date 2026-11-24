open Lwt.Infix
module R=Ocaml_shell_compat_arguments_reference
module Native=Production_compat_argument_binding
module Raw=Ocaml_shell_compat_arguments_full_reference
module A=Shell_compat_arguments_adapter
module P=Shell_compat_arguments
open R
let checked=ref 0 and compared=ref 0
let ensure text condition=incr checked;if not condition then failwith text
let error=function Harness_failure _ as e->raise e|e->Printexc.to_string e
let phase p=match Lwt.state p with Lwt.Return value->`Return value|Lwt.Fail e->`Fail(error e)|Lwt.Sleep->`Pending
let copy s=Bytes.to_string(Bytes.of_string s)
let replace_fields record fields body=
 let record=Obj.repr record in let old=List.map(fun(i,v)->i,Obj.field record i,v)fields in
 List.iter(fun(i,_,v)->Obj.set_field record i v)old;
 Fun.protect body~finally:(fun()->List.iter(fun(i,v,_)->Obj.set_field record i v)old)
let with_observations body =
 let fields = [0,Obj.repr R.filter;1,Obj.repr R.starts_with;2,Obj.repr R.length;3,Obj.repr R.substring;4,Obj.repr R.context] in
 replace_fields A.native fields (fun () ->
   replace_fields Shell_compat_arguments_native.native fields body)
let operations=[Command.Builtin_egrep;Command.Builtin_fgrep;Command.Builtin_ugrep;Command.Builtin_bfs;Command.Builtin_md5sum]
let fixtures=[[];[""];["x"];["--ignore-files"];["--hidden"];["--encoding="];["--encoding=utf8"];["--Encoding=utf8"];["--hidden";"x";"--ignore-files";"--encoding=ascii";"tail"];
 ["-S"];["-S";"x"];["-S";"x";"tail"];["-regextype";"findutils-default";"tail"];["-regextype";"other";"-S";"x"];
 ["-S";"x";"-regextype";"findutils-default";"tail"];["x";"-S";"not-leading"];["--";"-S";"x"];["\000\255";"x"]]
type case={operation:Command.builtin_kind;name:string;args:string list;mode:int;mutation:int;cancel:bool;alias:bool}
let base={operation=Command.Builtin_ugrep;name="sha256sum";args=["x"];mode=0;mutation=0;cancel=false;alias=false}
let capture ?fault_at ?(fault=Fault 77) original c=
 R.events:=[];R.failure:=None;R.ordinal:=0;R.hook:=(fun _->());R.mode:=c.mode;R.raw:=[];Queue.clear R.queue;R.arguments:=None;R.prefix_operand:=None;R.prefix_literals:=[];R.record_arguments:=true;
 let name=copy c.name in let args=if c.alias then List.map(fun _->name)c.args else List.map copy c.args in
 let env=[copy"X",copy"value"]and path=copy"/initial"and input()=Lwt.return"input"in
 let stdout _=Lwt.return_unit and stderr _=Lwt.return_unit in
 let context_value={Cmd.cwd=path;env;out=stdout;err=stderr;stdin=input;piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
 let ctx()=context_value in
 let once=ref false and aliases=ref[]in
 let change text=if Stdlib.String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'X'in
 R.hook:=(fun label->if not !once then match c.mutation,label with
 |1,"context.before"->once:=true;change name
 |2,"context.after"->once:=true;List.iter change args
 |3,"prefix"->once:=true;Option.iter change !(R.prefix_operand)
 |4,"length"->once:=true;change name
 |5,"substring"->once:=true;change name
 |6,"predicate"->once:=true;List.iter change args
 |7,"filter"->once:=true;List.iter change args
 |_ ->());
 R.argument_hook:=(fun _ ctx received->
  let rec tail_alias values=values==received||match values with []->false|_::rest->tail_alias rest in
  aliases:=[ctx==context_value;ctx.Cmd.env==env;ctx.cwd==path;ctx.stdin==input;ctx.out==stdout;ctx.err==stderr;
   received==args;tail_alias args;(match received with _::tail->tail==args|[]->false);
   List.for_all(fun text->List.exists(fun old->text==old)args||text="-E"||text="-F")received]);
 R.failure:=fault_at;R.fault:=fault;
 let observed=Lwt.with_value R.scope(Some"caller")(fun()->try `Promise((if original then R.run else Native.run)c.operation name args ctx)with Harness_failure _ as e->raise e|e->`Throw(error e))in
 let get()=match observed with `Promise p->`Phase(phase p)|`Throw text->`Throw text in
 let states=ref[get()]and before=List.rev !(R.events)in
 (match observed with `Promise p when c.cancel->Lwt.cancel p|_->());
 while not(Queue.is_empty R.queue)do let wake=Queue.take R.queue in Lwt.with_value R.scope(Some"resolver")wake;states:=get()::!states done;
 states:=get()::!states;
 let result=List.rev !states,before,List.rev !(R.events),name,args,!aliases in
 R.failure:=None;R.hook:=(fun _->());R.argument_hook:=(fun _ _ _->());R.arguments:=None;R.prefix_operand:=None;result
let compare_case ?fault_at ?fault c=
 let old=capture ?fault_at ?fault true c and fresh=capture ?fault_at ?fault false c in
 incr checked;incr compared;if old<>fresh then begin
  let show(states,_,events,_,_,_)=String.escaped(Marshal.to_string states[])^"\n"^String.concat"\n"(List.map(fun(n,v,s)->n^":"^String.concat"|"v^"@"^Option.value s~default:"none")events)in
  failwith(Printf.sprintf"compat mismatch%d name%S args[%s] mode%d mutation%d fault%s\nOLD\n%s\nNEW\n%s" !compared c.name(String.concat"|"c.args)c.mode c.mutation(Option.fold~none:"none"~some:string_of_int fault_at)(show old)(show fresh))
 end;old
let ()=with_observations(fun()->
 List.iter(fun operation->List.iter(fun args->for mode=0 to 5 do for mutation=0 to 7 do
  ignore(compare_case{base with operation;args;mode;mutation;cancel=mode=5});ignore(compare_case{base with operation;args;mode;mutation;cancel=mode=5;alias=true})
 done done)fixtures)operations;
 List.iter(fun operation->List.iter(fun args->List.iter(fun mode->
  let c={base with operation;args;mode}in let _,_,events,_,_,_=compare_case c in
  List.iteri(fun i _->ignore(compare_case~fault_at:i c))events
 )[0;3])[["--hidden";"kept"];["-S";"x";"tail"]])operations;
 Printf.printf"PASS: %d raw/current actual-arm alias/filter/strip/context/order/fault/scope/promise comparisons\n%!" !compared)
let actual_io()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()
let setup_tree()=
 Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p"/after");ignore(Vfs.mkdir_p"/tree");
 Vfs.install"/data"(Vfs.new_file"x\ny\n");Vfs.install"/after/data"(Vfs.new_file"after\n");Vfs.install"/tree/file"(Vfs.new_file"x\n")
let actual original io argv stdin output=if original then Raw.command io argv~stdin output else Shell.command io argv~stdin output
let ()=with_observations(fun()->
 let fixtures=[["egrep";"x";"data"];["fgrep";".";"data"];["ugrep";"--hidden";"--ignore-files";"--encoding=UTF8";"x";"data"];
  ["bfs";"-S";"ignored";"-regextype";"findutils-default";"tree";"-print"];["bfs";"-S"];["bfs";"-regextype";"other";"tree"];
  ["md5sum";"data"];["sha256sum";"data"];["sha1sum";"missing"];["egrep";"x"];["ugrep";"--ignore-files"]]in
 List.iter(fun argv->List.iter(fun mode->for mutation=0 to 2 do
  let run original=
   setup_tree();R.events:=[];R.failure:=None;R.ordinal:=0;R.mode:=mode;R.raw:=[];Queue.clear R.queue;R.prefix_literals:=[];R.prefix_operand:=None;R.hook:=(fun _->());
   let io=actual_io()and argv=List.map copy argv and outputs=ref[]in io.piped<-true;
   let stdin()=Lwt.return"x\ninput\n"in
   let write flag text=R.emit(if flag then"output.error"else"output.text")[text];outputs:=(flag,copy text)::!outputs;R.wait()in
   let out={Shell.o=write false;e=write true}and once=ref false in
   R.hook:=(fun label->if not !once then match mutation,label with
    |1,"context.before"->once:=true;io.state<-Shell_state.with_cwd io.state"/after"
    |2,"predicate"->once:=true;List.iter(fun value->if Stdlib.String.length value>0 then Bytes.set(Bytes.unsafe_of_string value)0 'X')(List.tl argv)
    |_ ->());
   let observed=Lwt.with_value R.scope(Some"caller")(fun()->try `Promise(actual original io argv stdin out)with Harness_failure _ as e->raise e|e->`Throw(error e))in
   let get()=match observed with `Promise p->`Phase(phase p)|`Throw text->`Throw text in let before=get()in
   (match observed with `Promise p when mode=5->Lwt.cancel p|_->());
   while not(Queue.is_empty R.queue)do Lwt.with_value R.scope(Some"resolver")(Queue.take R.queue)done;
   R.hook:=(fun _->());before,get(),List.rev !(R.events),List.rev !outputs,io.Shell.state.Shell_state.state_cwd,argv in
  ensure"whole raw/current public compatibility command differed"(run true=run false)
 done)[0;1;2;3;4;5])fixtures;
 Printf.printf"PASS: frozen whole-shell/current public records, actual checked callees and async/fault contexts (%d checks)\n%!" !checked)
let ()=with_observations(fun()->
 List.iter(fun original->List.iter(fun operation->
  R.mode:=0;R.failure:=None;R.hook:=(fun _->());R.argument_hook:=(fun _ _ _->());R.record_arguments:=true;
  let args=[copy"operand"]in
  let context()={Cmd.cwd="/";env=[];stdin=Cmd.no_input;out=(fun _->Lwt.return_unit);err=(fun _->Lwt.return_unit);piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  let run()=R.arguments:=None;ignore((if original then R.run else Native.run)operation"egrep"args context);
   match !(R.arguments)with Some(flag::rest)->ensure"flag prefix copied original tail"(rest==args);flag|_->raise(Harness_failure"flag role not observed")in
  let first=run()and second=run()in ensure"E/F role lost repeated static identity"(first==second);
  let saved=copy first in Bytes.set(Bytes.unsafe_of_string first)1 'X';
  let third=run()in ensure"E/F static literal mutation did not persist"(third==first&&third.[1]='X');
  Bytes.blit_string saved 0(Bytes.unsafe_of_string first)0(Stdlib.String.length saved)
 )[Command.Builtin_egrep;Command.Builtin_fgrep])[true;false];R.arguments:=None;
 Printf.printf"PASS: raw/current E/F literal role pointer/mutation persistence and borrowed argv tail (%d checks)\n%!" !checked)
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some(Obj.repr value));slot
let watched:(string*Obj.t Weak.t)list ref=ref[]
let collect()=Gc.full_major();Gc.full_major()
let snapshot()=collect();List.map(fun(name,slot)->name,Weak.check slot 0)!watched
let launch_tail original operation=
 let reader_payload=copy(String.make 1048576 'R')and input_payload=copy(String.make 1048576 'I')
 and output_payload=copy(String.make 1048576 'O')and error_payload=copy(String.make 1048576 'E')in
 let input()=Lwt.return input_payload in
 let output text=ignore(Sys.opaque_identity output_payload);R.emit"callee.output"[text];R.wait()in
 let error text=ignore(Sys.opaque_identity error_payload);R.emit"callee.error"[text];R.wait()in
 let io=Shell.make_io~read:(fun _ _->Lwt.return reader_payload)~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 io.piped<-true;
 let name,args,removed=match operation with
 |0->copy"egrep",[copy"x";copy"data"],None
 |1->copy"fgrep",[copy"x";copy"data"],None
 |2->let removed=copy"--hidden"in copy"ugrep",[removed;copy"--encoding=UTF8";copy"x";copy"data"],Some removed
 |3->let removed=copy(String.make 1048576 'S')in copy"bfs",[copy"-S";removed;copy"tree";copy"-print"],Some removed
 |_->copy"sha256sum",[copy"data"],None in
 let argv=name::args and out={Shell.o=output;e=error}in
 watched:=["io",weak io;"reader-payload",weak reader_payload;"stdin",weak input;"input-payload",weak input_payload;
  "out",weak out;"stdout-payload",weak output_payload;"stderr-payload",weak error_payload;
  "argv",weak argv;"args",weak args;"name",weak name]@(match removed with None->[]|Some value->["removed-word",weak value]);
 actual original io argv input out
let tail_case original operation cancel=
 setup_tree();R.mode:=(if cancel then 5 else 3);R.events:=[];R.failure:=None;R.raw:=[];Queue.clear R.queue;R.arguments:=None;R.record_arguments:=false;R.argument_hook:=(fun _ _ _->());R.prefix_operand:=None;
 let stages=ref[]in R.hook:=(fun name->if List.mem name["filter";"predicate";"prefix";"context.before";"context.after";"length";"substring";"callee.clock";"callee.read";"callee.output";"callee.error"]then stages:=(name,snapshot())::!stages);
 let promise=Lwt.with_value R.scope(Some"caller")(fun()->launch_tail original operation)in
 ensure"tail public command did not reach pending output"(phase promise=`Pending);
 let pending=snapshot()in
 if cancel then Lwt.cancel promise else
  while not(Queue.is_empty R.queue)do Lwt.with_value R.scope(Some"resolver")(Queue.take R.queue)done;
 ensure"tail public command did not settle"(phase promise<>`Pending);
 let after=snapshot()in R.hook:=(fun _->());watched:=[];
 List.rev !stages,pending,after
let ()=with_observations(fun()->
 let frozen=Search_walk_adapter.runtime and current=Search_walk_runtime.native in
 let original_clock= !(Vfs.now)in
 let observe read ctx path=R.emit"callee.read"[path];read ctx path in
 replace_fields frozen[3,Obj.repr(observe frozen.read_path)](fun()->
 replace_fields current[3,Obj.repr(observe current.read_path)](fun()->
  Fun.protect(fun()->Vfs.now:=(fun()->R.emit"callee.clock"[];original_clock());
   for operation=0 to 4 do List.iter(fun cancel->
    let old=tail_case true operation cancel and fresh=tail_case false operation cancel in
    if old<>fresh then begin
     let show(stages,pending,after)=let row values=String.concat","(List.map(fun(n,b)->n^"="^string_of_bool b)values)in
      String.concat"\n"(List.map(fun(n,v)->n^":"^row v)stages)^"\npending:"^row pending^"\nafter:"^row after in
     Printf.eprintf"TAIL operation%d cancel%b\nOLD\n%s\nNEW\n%s\n%!"operation cancel(show old)(show fresh)
    end;
    ensure"genuine public command-frame/ctx/callee lifetime mismatch"(old=fresh);
    let stages,_,after=old in
    ensure"tail probe missed actual context callback"(List.exists(fun(n,_)->n="context.before")stages);
    ensure"settled/cancelled public compatibility command retained providers"(List.for_all(fun(_,live)->not live)after)
   )[false;true]done
  )~finally:(fun()->Vfs.now:=original_clock)));
 R.record_arguments:=true;
 Printf.printf"PASS: genuine tail whole-public raw/production frame/filter/ctx/callee/pending/settle/cancel Weak phases (%d checks)\n%!" !checked)
let last values=List.hd(List.rev values)
let ()=with_observations(fun()->
 List.iter(fun name->List.iter(fun length->R.forced_length:=length;
  ignore(compare_case{base with operation=Command.Builtin_md5sum;name;args=["file"];mutation=0})
 )[None;Some min_int;Some max_int;Some(-1);Some 0;Some 1;Some 2;Some 3])["";"sum";"md5sum";"sha256sum"];
 R.forced_length:=None;
 let states,_,events,_,_,_=compare_case{base with operation=Command.Builtin_md5sum;name=""}in
 ensure"checksum invalid slice did not throw synchronously after ctx"(match last states with `Throw _->List.map(fun(n,_,_)->n)events=["context.before";"context.after";"length";"substring"]|_->false);
 let _,_,events,_,_,_=compare_case{base with operation=Command.Builtin_ugrep;args=["--hidden";"kept"]}in
 ensure"ugrep context ran before filter/prefix"(List.map(fun(n,_,_)->n)events=["filter";"predicate";"predicate";"prefix";"context.before";"context.after";"delegate.grep"]);
 List.iter(fun mode->let _,_,events,_,_,_=compare_case{base with mode}in ensure"delayed delegate continuation lost caller scope"(List.for_all(fun(_,_,scope)->scope=Some"caller")events))[0;3;4];
 List.iter(fun position->let guarded=try ignore(capture~fault_at:position~fault:(Harness_failure"driver")false base);false with Harness_failure"driver"->true in
  ensure"harness invariant was compared as a command result"guarded)[0;1;2;3;4];
 Printf.printf"PASS: nativeword length/subtract, invalid substring and exact ctx/filter order, strict drivers (%d checks)\n%!" !checked)
let ()=with_observations(fun()->
 R.mode:=0;R.failure:=None;R.hook:=(fun _->());R.argument_hook:=(fun _ _ _->());R.record_arguments:=true;
 let tail=[copy"tail"]in
 let args=List.fold_left(fun args _->"-S"::"unused"::args)tail(List.init 500000 Fun.id)in
 let context()={Cmd.cwd="/";env=[];stdin=Cmd.no_input;out=(fun _->Lwt.return_unit);err=(fun _->Lwt.return_unit);piped=false;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
 List.iter(fun original->R.arguments:=None;let result=(if original then R.run else Native.run)Command.Builtin_bfs"bfs"args context in
  ensure"million bfs args acquired a new budget"(phase result=`Return 17);
  ensure"million bfs strip rebuilt returned tail"(Option.get !(R.arguments)==tail)
 )[true;false];
 let args=List.init 200001(fun i->if i mod 3=0 then"--hidden"else"kept")in
 List.iter(fun original->R.arguments:=None;let result=(if original then R.run else Native.run)Command.Builtin_ugrep"ugrep"args context in
  ensure"large native generic filter did not complete"(phase result=`Return 17);
  ensure"large generic filter changed count"(List.length(Option.get !(R.arguments))=133334)
 )[true;false];
 R.arguments:=None;
 Printf.printf"PASS: 1000001-element bfs uncapped traversal/borrowed tail and200001-element native generic filter (%d checks;%d comparisons)\n%!" !checked !compared)
let ()=with_observations(fun()->
 let alphabet=["-S";"x";"-regextype";"findutils-default";"other"]in
 let rec words count=if count=0 then[[]]else List.concat_map(fun first->List.map(fun rest->first::rest)(words(count-1)))alphabet in
 for count=0 to 5 do List.iter(fun args->ignore(compare_case{base with operation=Command.Builtin_bfs;args}))(words count)done;
 let random=Random.State.make[|0x434f4d50;1729|]in
 let tokens=["--ignore-files";"--hidden";"--encoding=";"--encoding=utf8";"--Encoding=x";"--hiddenx";"";"\000\255";"x"]in
 for _=1 to 3000 do
  let args=List.init(Random.State.int random 18)(fun _->List.nth tokens(Random.State.int random(List.length tokens)))in
  ignore(compare_case{base with operation=Command.Builtin_ugrep;args;mutation=Random.State.int random 8})
 done;
 Printf.printf"PASS: exhaustive short bfs grammars, randomized filtering, borrowed suffix/strings (%d checks;%d comparisons)\n%!" !checked !compared)
