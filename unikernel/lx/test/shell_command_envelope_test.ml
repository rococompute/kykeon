open Lwt.Infix
module R=Ocaml_shell_command_envelope_reference
module Native=Production_command_envelope_binding
module Raw=Ocaml_shell_command_envelope_full_reference
module P=Shell_command_envelope
open R
let checks=ref 0 and comparisons=ref 0
let ensure text condition=incr checks;if not condition then failwith text
let error=function Harness_failure _ as exn->raise exn|exn->Printexc.to_string exn
let phase promise=match Lwt.state promise with Lwt.Return value->`Return value|Lwt.Fail exn->`Fail(error exn)|Lwt.Sleep->`Pending
let copy text=Bytes.to_string(Bytes.of_string text)
let io ()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/initial"~env:["PATH","/a::/b";"X","one"]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()
let actual_command original io argv stdin out=if original then Raw.command io argv~stdin out else Shell.command io argv~stdin out
let node kind=Vfs.mk kind 0o755
let names=["";"plain";"a/b";"/first";"/";"//";"../relative";"git";"echo";"builtin/path";"\000/\255"]
type case={name:string;first:int;second:int;mode:int;delay:int;mutation:int;cancel:bool;empty:bool;alias:bool}
let base={name="plain";first=0;second=0;mode=0;delay=0;mutation=0;cancel=false;empty=false;alias=false}
let capture ?fault_at ?(fault=Fault 77) original c=
 R.record_references:=true;R.real_lookup:=false;R.events:=[];R.failure:=None;R.ordinal:=0;R.hook:=(fun _->());R.delay:=c.delay;R.raw:=[];Queue.clear R.queue;
 R.mode:=c.mode;R.contexts:=None;R.delegated_argv:=None;R.classified_args:=None;R.default_reply:=None;
 let io=io()and name=copy c.name and target=copy"echo"in
 let nodes=[node(Vfs.File{data=Vfs.Mem{b=Bytes.empty;size=0}});node(Vfs.Builtin target);node(Vfs.Dir(Hashtbl.create 1))]in
 let answer n=if n=0 then None else Some(List.nth nodes(n-1))in
 R.replies:=[answer c.first;answer c.second];
 let args=if c.alias then[name;name]else[copy"arg";copy"tail"]in
 let argv=if c.empty then[]else name::args in
 let outputs=ref[]and called=ref[]and once=ref false and contains=ref 0 and lookups=ref 0 and selected_target=ref None in
 let stdin()=called:="stdin"::!called;Lwt.return"input"in
 let stdout text=R.emit"stdout.call"[text];outputs:=(false,copy text)::!outputs;R.pending"stdout.wait"()in
 let stderr text=R.emit"stderr.call"[text];outputs:=(true,copy text)::!outputs;R.pending"stderr.wait"()in
 let out={Shell.o=stdout;e=stderr}in
 let change text ch=if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 ch in
 R.hook:=(fun label->
  if label="contains"then incr contains;if label="lookup"then incr lookups;
  if not !once then match c.mutation,label with
  |1,"contains"->once:=true;change name '/'
  |2,"contains"->once:=true;change name 'x'
  |3,"lookup"->once:=true;io.state<-Shell_state.with_cwd io.state"/after-lookup"
  |4,"lookup"->once:=true;change name '/'
  |5,"lookup"when !lookups=2->once:=true;change name 'x'
  |6,"basename"->once:=true;change name '/'
  |7,"kind"->once:=true;List.iter(fun n->n.Vfs.kind<-Vfs.Builtin(copy"false"))nodes
  |8,"kind"->once:=true;change target 'X'
  |9,"cwd"->once:=true;io.state<-Shell_state.with_cwd io.state"/next-cwd"
  |10,"classify"->once:=true;io.state<-Shell_state.with_cwd io.state"/classified";change name 'z'
  |11,"piped"->once:=true;io.piped<-true;io.state<-Shell_state.with_env io.state["X","new"]
  |12,"stderr"->once:=true;io.state<-Shell_state.with_cwd io.state"/context"
  |13,"env"->once:=true;io.state<-Shell_state.with_env io.state["X","later"];io.state<-Shell_state.with_cwd io.state"/late-cwd"
  |14,"delegate"->once:=true;List.iter(fun text->change text 'D')args
  |15,"stderr"->once:=true;Obj.set_field(Obj.repr out)0(Obj.repr stderr)
  |16,"piped"->once:=true;Obj.set_field(Obj.repr out)1(Obj.repr stdout)
  |_ ->());
 R.dispatch_hook:=(fun _ observed_argv selected borrowed->selected_target:=Some(selected==target);called:=(selected^":"^string_of_int(List.length borrowed))::!called;ensure"dispatch lost original argv spine"(observed_argv==argv));
 R.failure:=fault_at;R.fault:=fault;
 let start()=(if original then R.command else Native.command)io argv~stdin out in
 let observed=Lwt.with_value R.context(Some"caller")(fun()->try `Promise(start())with Harness_failure _ as exn->raise exn|exn->`Throw(error exn))in
 let get()=match observed with `Promise promise->`Phase(phase promise)|`Throw text->`Throw text in
 let states=ref[get()]and before=List.rev !(R.events)in
 (match observed with `Promise promise when c.cancel->Lwt.cancel promise|_->());
 while not(Queue.is_empty R.queue)do let wake=Queue.take R.queue in Lwt.with_value R.context(Some"resolver")wake;states:=get()::!states done;
 states:=get()::!states;
 let aliases=Option.map(fun values->values==argv)!(R.delegated_argv),Option.map(fun values->values==args)!(R.classified_args), !selected_target in
 let ctx=Option.map(fun ctx->ctx.Cmd.cwd,ctx.env,ctx.piped,ctx.stdin==stdin,ctx.out==stdout,ctx.err==stderr,ctx.env==io.state.state_env,ctx.cwd==io.state.state_cwd)!(R.contexts)in
 let result=List.rev !states,before,List.rev !(R.events),List.rev !outputs,List.rev !called,io.Shell.state.Shell_state.state_cwd,io.state.state_env,io.piped,args,ctx,aliases,name,target in
 R.failure:=None;R.hook:=(fun _->());R.dispatch_hook:=(fun _ _ _ _->());R.contexts:=None;R.delegated_argv:=None;R.classified_args:=None;
 result
let compare_case ?fault_at ?fault c=
 let old=capture ?fault_at ?fault true c and fresh=capture ?fault_at ?fault false c in
 incr checks;incr comparisons;if old<>fresh then begin
  let show(states,_,events,_,_,_,_,_,_,_,_,_,_)=String.escaped(Marshal.to_string states[])^"\n"^String.concat"\n"(List.map(fun(n,v,s)->n^":"^String.concat"|"v^"@"^Option.value s~default:"none")events)in
  failwith(Printf.sprintf"envelope mismatch%d name%S first%d second%d mode%d delay%d mutation%d fault%s\nOLD\n%s\nNEW\n%s" !comparisons c.name c.first c.second c.mode c.delay c.mutation(Option.fold~none:"none"~some:string_of_int fault_at)(show old)(show fresh))
 end;old
let ()=
 List.iter(fun name->for first=0 to 3 do for second=0 to 3 do for mutation=0 to 16 do
  ignore(compare_case{base with name;first;second;mutation;mode=2;alias=true})
 done done done)names;
 List.iter(fun mode->List.iter(fun delay->List.iter(fun name->for mutation=0 to 16 do
  ignore(compare_case{base with mode;delay;name;mutation;first=0;second=2;alias=true;cancel=delay=5})
 done)["plain";"builtin/path";"git"])[0;1;2;3;4;5])[0;1;2;3];
 List.iter(fun mode->List.iter(fun delay->List.iter(fun name->
  let c={base with mode;delay;name;second=2;mutation=13}in let _,_,events,_,_,_,_,_,_,_,_,_,_=compare_case c in
  List.iteri(fun index _->ignore(compare_case~fault_at:index c))events
 )["plain";"builtin/path";"git"])[0;3])[0;1;2;3];
 ignore(compare_case{base with empty=true;mode=2;delay=2});
 Printf.printf"PASS: %d raw/current-prefix lookup/field/alias/mutation/fault/scope/promise comparisons (%d checks)\n%!" !comparisons !checks
(* Instrument the actual immutable leaf records only, restoring each field
   afterwards. No per-invocation facade can keep public capabilities alive. *)
let replace_fields record replacements body=
 let record=Obj.repr record in
 let saved=List.map(fun(index,value)->index,Obj.field record index,value)replacements in
 List.iter(fun(index,_,value)->Obj.set_field record index value)saved;
 Fun.protect body~finally:(fun()->List.iter(fun(index,value,_)->Obj.set_field record index value)saved)
let with_actual_observations body=
 replace_fields Shell.command_name_native
 [0,Obj.repr(fun name->R.String.contains name '/');1,Obj.repr R.Observed.cwd;
  2,Obj.repr(fun cwd name->R.Vfs.lookup ~cwd name);
  3,Obj.repr(fun node->match R.Observed.kind node with Vfs.Builtin name->Some name|_->None);
  4,Obj.repr R.Filename.basename]
 (fun()->replace_fields Shell.command_context_native
  [0,Obj.repr R.Observed.piped;1,Obj.repr R.Observed.error;2,Obj.repr R.Observed.output;
   3,Obj.repr R.Observed.env;4,Obj.repr R.Observed.cwd;
   7,Obj.repr(fun(_,out)->R.Observed.error out)]body)
let setup_tree()=
 Hashtbl.reset(Vfs.entries Vfs.root);
 ignore(Vfs.mkdir_p"/initial");ignore(Vfs.mkdir_p"/after");
 Vfs.install"/existing"(node(Vfs.Builtin"echo"));
 Vfs.install"/initial/plain"(node(Vfs.Builtin"echo"));
 Vfs.install"/initial/data"(Vfs.new_file"contents")
let ()=with_actual_observations(fun()->
 List.iter(fun argv->List.iter(fun delivery->
  let run original=
   setup_tree();R.real_lookup:=true;R.failure:=None;R.ordinal:=0;R.events:=[];R.delay:=delivery;R.raw:=[];Queue.clear R.queue;R.hook:=(fun _->());
   let io=io()and output=ref[]in
   let write flag text=R.emit(if flag then"actual.stderr"else"actual.stdout")[text];output:=(flag,copy text)::!output;R.pending"actual.output"()in
   let out={Shell.o=write false;e=write true}in
   let observed=Lwt.with_value R.context(Some"caller")(fun()->try `Promise(actual_command original io argv Cmd.no_input out)with Harness_failure _ as e->raise e|e->`Throw(error e))in
   let state()=match observed with `Promise p->`Phase(phase p)|`Throw text->`Throw text in
   let before=state()in
   (match observed with `Promise p when delivery=5->Lwt.cancel p|_->());
   while not(Queue.is_empty R.queue)do let wake=Queue.take R.queue in Lwt.with_value R.context(Some"resolver")wake done;
   before,state(),List.rev !output,List.rev !(R.events),io.Shell.state.Shell_state.state_cwd,io.state.state_env in
  ensure"whole frozen/actual public command envelope differed"(run true=run false)
 )[0;1;2;3;4;5])
 [[];["true"];["false"];["echo";"hello"];["/existing";"hello"];["missing/path";"arg"];
  ["cat";"data"];["git";"status"];["expr";"1";"+";"2"];["pwd"];
  ["env";"X=two";"echo";"context"];["xargs";"echo"]];
 Printf.printf"PASS: frozen whole-shell/current actual public IO/out commands with native field observations (%d checks)\n%!" !checks)
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some(Obj.repr value));slot
let collect()=Gc.full_major();Gc.full_major()
let watch:(string*Obj.t Weak.t)list ref=ref[]
let watched()=collect();List.map(fun(name,slot)->name,Weak.check slot 0)!watch
let prepare_tail original whole action_promise=
 let read_payload=copy(String.make 1048576 'R')and input_payload=copy(String.make 1048576 'I')
 and output_payload=copy(String.make 1048576 'O')and error_payload=copy(String.make 1048576 'E')in
 let stdin()=Lwt.return input_payload in
 let stdout text=ignore(Sys.opaque_identity output_payload);R.emit"tail.stdout"[text];Lwt.return_unit in
 let stderr text=ignore(Sys.opaque_identity error_payload);R.emit"tail.stderr"[text];Lwt.return_unit in
 let io=Shell.make_io~read:(fun _ _->Lwt.return read_payload)~write:(fun _ _->Lwt.return_unit)~cwd:"/initial"~env:[]
  ~action:(fun ~cwd:_ args ~stdin:_->
   let identity=match List.assoc_opt"argv"!watch with Some slot->Option.fold~none:false~some:(fun value->value==Obj.repr args)(Weak.get slot 0)|None->raise(Harness_failure"missing argv witness")in
   ensure"whole public external dispatch copied original argv spine"identity;
   R.emit"tail.action"[];action_promise)()in
 io.piped<-true;
 let out={Shell.o=stdout;e=stderr}in
 let name=copy"unknown/missing"and argument=copy(String.make 1048576 'A')in let args=[argument]in let argv=name::args in
 watch:=["io",weak io;"read-payload",weak read_payload;"stdin",weak stdin;"input-payload",weak input_payload;
  "out",weak out;"stdout-payload",weak output_payload;"stderr-payload",weak error_payload;
  "argv",weak argv;"args",weak args;"name",weak name;"argument",weak argument];
 (* This is a genuine tail call: no returned tuple/caller closure roots any
    capability. The observer functions close only over weak slots. *)
 if whole then actual_command original io argv stdin out
 else(if original then R.command else Native.command)io argv~stdin out
let tail_observation original whole cancel=
 setup_tree();R.real_lookup:=whole;R.default_reply:=None;R.replies:=[];R.failure:=None;R.events:=[];R.ordinal:=0;R.delay:=(if whole||cancel then 5 else 3);R.raw:=[];Queue.clear R.queue;
 R.mode:=0;R.record_references:=false;R.contexts:=None;R.classified_args:=None;R.delegated_argv:=None;R.dispatch_hook:=(fun _ _ _ _->());
 let stages=ref[]in R.hook:=(fun name->if List.mem name["lookup";"classify";"delegate";"tail.action"]then stages:=(name,watched())::!stages);
 let action,wake=Lwt.task()in
 let promise=Lwt.with_value R.context(Some"caller")(fun()->prepare_tail original whole action)in
 ensure"tail capability fixture did not remain pending"(phase promise=`Pending);
 let pending=watched()in
 if cancel then Lwt.cancel promise else if whole then Lwt.with_value R.context(Some"resolver")(fun()->Lwt.wakeup wake(Some(7,"output","error")))else begin
  if Queue.is_empty R.queue then raise(Harness_failure"missing tail-body completion");
  Lwt.with_value R.context(Some"resolver")(Queue.take R.queue)
 end;
 ensure"tail capability fixture did not settle"(phase promise<>`Pending);
 let after=watched()in R.hook:=(fun _->());watch:=[];
 List.rev !stages,pending,after
let ()=with_actual_observations(fun()->
 List.iter(fun whole->List.iter(fun cancel->
  let old=tail_observation true whole cancel and fresh=tail_observation false whole cancel in
  ensure"genuine tail-entry/pending/delegate public capability lifetime differed"(old=fresh);
  let stages,_,after=old in
  ensure"tail probe did not observe a real lookup"(List.exists(fun(name,_)->name="lookup")stages);
  ensure"terminal tail command retained a capability"(List.for_all(fun(_,live)->not live)after)
 )[false;true])[false;true];
 R.record_references:=true;
 Printf.printf"PASS: genuine tail raw/actual lookup/classify/delegate/pending/settle/cancel capability lifetimes (%d checks)\n%!" !checks)
let nested_tail_observation original cancel=
 setup_tree();R.real_lookup:=false;R.default_reply:=None;R.replies:=[];R.failure:=None;R.events:=[];R.ordinal:=0;R.delay:=0;R.raw:=[];Queue.clear R.queue;
 R.hook:=(fun _->());R.mode:=2;R.record_references:=true;R.contexts:=None;R.classified_args:=None;R.delegated_argv:=None;
 let ignored=Lwt.return_none in
 let first=prepare_tail original false ignored in ensure"context fixture did not finish"(phase first=`Return 41);
 R.classified_args:=None;R.delegated_argv:=None;R.record_references:=false;R.mode:=0;R.delay:=(if cancel then 5 else 3);
 let stages=ref[]in R.hook:=(fun name->if List.mem name["stderr";"lookup";"classify";"delegate"]then stages:=(name,watched())::!stages);
 let launch()=
  let ctx=match !(R.contexts)with Some ctx->ctx|None->raise(Harness_failure"missing raw context")in R.contexts:=None;
  let input_payload=copy(String.make 1048576 'N')and writer_payload=copy(String.make 1048576 'W')in
  let stdin()=Lwt.return input_payload and writer text=ignore(Sys.opaque_identity writer_payload);R.emit"nested.stdout"[text];Lwt.return_unit in
  let args=[copy"nested/missing";copy"operand"]in
  watch:= !watch@["nested-input",weak stdin;"nested-input-payload",weak input_payload;"nested-writer-payload",weak writer_payload;"nested-argv",weak args];
  ctx.Cmd.run args ~stdin ~out:writer in
 let promise=Lwt.with_value R.context(Some"nested-caller")launch in
 ensure"nested context runner was not pending"(phase promise=`Pending);
 let pending=watched()in
 if cancel then Lwt.cancel promise else begin
  if Queue.is_empty R.queue then raise(Harness_failure"missing nested runner completion");
  Lwt.with_value R.context(Some"nested-resolver")(Queue.take R.queue)
 end;
 ensure"nested runner did not settle"(phase promise<>`Pending);
 let after=watched()in R.hook:=(fun _->());watch:=[];
 List.rev !stages,pending,after
let ()=
 List.iter(fun cancel->
  let old=nested_tail_observation true cancel and fresh=nested_tail_observation false cancel in
  if old<>fresh then begin
   let show(stages,pending,after)=let row values=String.concat","(List.map(fun(name,live)->name^"="^string_of_bool live)values)in
    String.concat"\n"(List.map(fun(name,values)->name^":"^row values)stages)^"\npending:"^row pending^"\nafter:"^row after in
   Printf.eprintf"NESTED OLD\n%s\nNESTED NEW\n%s\n%!"(show old)(show fresh)
  end;
  ensure"genuine ctx.run tail/error-projection provider lifetime differed"(old=fresh);
  let stages,_,after=old in
  let first_lookup=List.find_opt(fun(name,_)->name="lookup")stages in
  ensure"nested context did not invoke its command envelope"(Option.is_some first_lookup);
  (match first_lookup with Some(_,values)->ensure"ctx.run captured original stdin or replaced output record"(List.assoc"stdin"values=false&&List.assoc"input-payload"values=false&&List.assoc"out"values=false&&List.assoc"stdout-payload"values=false)|None->());
  ensure"completed nested command retained capabilities"(List.for_all(fun(_,live)->not live)after)
 )[false;true];R.record_references:=true;
 Printf.printf"PASS: genuine nested ctx.run raw/current field/delegate/pending/settle/cancel provider pruning (%d checks)\n%!" !checks
let ()=
 let states,_,events,_,_,_,_,_,_,_,_,_,_=compare_case{base with empty=true;delay=2}in
 ensure"empty public command observed a primitive or changed status"(states=[`Phase(`Return 0);`Phase(`Return 0)]&&events=[]);
 let _,_,_,_,_,_,_,_,_,_,(_,_,target_alias),_,_=compare_case{base with name="dir/path";first=0;second=2;alias=true}in
 ensure"builtin target string was copied instead of borrowed"(target_alias=Some true);
 let guarded=try ignore(capture~fault_at:0~fault:(Harness_failure"driver")false base);false with Harness_failure"driver"->true in
 ensure"driver failure was compared as a public command result"guarded;
 List.iter(fun delivery->let _,_,events,_,_,_,_,_,_,_,_,_,_=compare_case{base with delay=delivery;mode=1}in
  ensure"mapped output completion lost caller scope"(List.for_all(fun(_,_,scope)->scope=Some"caller")events))[0;3;4];
 Printf.printf"PASS: empty command, borrowed builtin target, strict driver and delayed caller-scope contracts (%d checks)\n%!" !checks
let ()=with_actual_observations(fun()->
 let args=List.init 1000000(fun _->"shared")in
 List.iter(fun original->
  setup_tree();R.real_lookup:=true;R.failure:=None;R.hook:=(fun _->());R.events:=[];
  let input=io()and out={Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  let answer=actual_command original input("true"::args)Cmd.no_input out in
  ensure"million argv command acquired a new traversal limit"(phase answer=`Return 0)
 )[true;false];
 let model original=
  R.real_lookup:=false;R.default_reply:=None;R.replies:=[];R.failure:=None;R.hook:=(fun _->());R.mode:=0;R.delay:=0;R.record_references:=true;R.classified_args:=None;R.delegated_argv:=None;
  R.dispatch_hook:=(fun _ _ _ borrowed->ensure"million argv tail was rebuilt"(borrowed==args));
  let input=io()and out={Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in let argv="missing/path"::args in
  let answer=(if original then R.command else Native.command)input argv~stdin:Cmd.no_input out in
  ensure"million argv envelope did not finish"(phase answer=`Return 43);
  ensure"million argv external spine was rebuilt"(Option.get !(R.delegated_argv)==argv)in
 model true;model false;R.dispatch_hook:=(fun _ _ _ _->());R.classified_args:=None;R.delegated_argv:=None;
 Printf.printf"PASS: million-element borrowed argv/public checked classifier, no new budget (%d checks; %d comparisons)\n%!" !checks !comparisons)
