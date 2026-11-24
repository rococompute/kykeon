module A=Shell_scope
module F=Ocaml_source_cd_adapter_reference
exception Fault
exception Missing
exception Returned of int
let key=Lwt.new_key()
let count=ref 0
let require name condition=incr count;if not condition then failwith name
let canonical=Shell.scope_canonical
let native=Shell.scope_native
let events=ref[]
let ordinal=ref 0
let failure=ref None
let failure_value=ref(Fault:exn)
let jobs:(unit->unit)Queue.t=Queue.create()
let emit name texts=
 events:=(name,texts,Lwt.get key)::!events;
 let i= !ordinal in incr ordinal;if !failure=Some i then raise !failure_value
let reset at error=events:=[];ordinal:=0;failure:=at;failure_value:=error;Queue.clear jobs
let response mode name texts value=
 emit name texts;
 match mode with
 |0->Lwt.return value|1->raise Fault|2->Lwt.fail Fault
 |_->let pending,wake=Lwt.task()in
  Lwt.on_cancel pending(fun()->emit(name^" canceled")[]);
  if mode<>5 then Queue.add(fun()->if Lwt.is_sleeping pending then
   if mode=4 then Lwt.wakeup_exn wake Fault else Lwt.wakeup wake value)jobs;
  pending
let error=function Fault->"fault"|Missing->"missing"|Returned n->"returned:"^string_of_int n|Lwt.Canceled->"canceled"|e->Printexc.to_string e
let observe pending=match Lwt.state pending with Lwt.Sleep->`Sleep|Lwt.Return n->`Return n|Lwt.Fail e->`Fail(error e)
let drive make state=
 let result=try `Promise(Lwt.with_value key(Some 41)make)with e->`Throw(error e)in
 let snapshot()=(match result with `Promise p->`Promise(observe p)|`Throw e->`Throw e),state(),List.rev !events in
 let seen=ref[snapshot()]in
 while not(Queue.is_empty jobs)do let wake=Queue.take jobs in
  Lwt.with_value key(Some 73)wake;seen:=snapshot()::!seen done;
 (match result with `Promise p when Lwt.is_sleeping p->Lwt.with_value key(Some 91)(fun()->Lwt.cancel p);seen:=snapshot()::!seen|_->());
 List.rev !seen
let frozen_source(e:int A.Source.effects)={F.paths=e.paths;read=e.read;positions=e.positions;put_positions=e.put_positions;script=e.script;returned=e.returned;report=e.report}
let frozen_cd(e:int A.Directory.effects)={F.cd_canonical=e.cd_canonical;cd_environment=e.cd_environment;cd_cwd=e.cd_cwd;resolve=e.resolve;directory=e.directory;missing=e.missing;set_variable=e.set_variable;put_cwd=e.put_cwd;cd_stdout=e.cd_stdout;cd_stderr=e.cd_stderr}
let source_case ?at ?(fault=Fault) frozen split readmode scriptmode writemode readerror returned arguments=
 reset at fault;
 let positions=ref["saved"]in
 let paths={A.path_native=native;path_canonical=canonical;
  path_environment=(fun()->emit"path environment"[];["PATH","/first:/second"]);
  cwd=(fun()->emit"path cwd"[];"/cwd");lookup=(fun cwd path->emit"path lookup"[cwd;path];if path="/second/tool"then Some 7 else None)}in
 let effects={A.Source.paths;
  read=(fun path->response readmode"read"[path](if readerror then Error"read problem"else Ok"body"));
  positions=(fun()->emit"positions"[];!positions);
  put_positions=(fun values->emit"put positions"values;positions:=values);
  script=(fun text->if returned then(emit"script returned"[text];raise(Returned 23))else response scriptmode"script"[text]19);
  returned=(fun e->emit"classify return"[error e];match e with Returned n->Some n|_->None);
  report=(fun text->response writemode"report"[text]())}in
 let old=frozen_source effects in
 let make()=if split then begin
  if frozen then let run=F.source_runner old in
   match F.source_prepare old(A.source_start native canonical"source"arguments)with
   |A.Source_read(path,next)->let callback=F.source_callback canonical old.report run next in Lwt.bind(old.read path)callback
   |A.Source_report problem->let text,status=A.source_report canonical problem in F.source_output old.report text status
   |other->run other
  else let run=A.source_runner effects in
   match A.source_prepare effects(A.source_start native canonical"source"arguments)with
   |A.Source_read(path,next)->let callback=A.source_callback canonical effects.report run next in Lwt.bind(effects.read path)callback
   |A.Source_report problem->let text,status=A.source_report canonical problem in A.source_output effects.report text status
   |other->run other
 end else if frozen then F.source old"source"arguments else A.source effects"source"arguments in
 drive make(fun()-> !positions)
let cd_case ?at ?(fault=Fault) frozen split outcome writemode arguments=
 reset at fault;
 let cwd=ref"/cwd"and variables=ref["HOME","/home";"OLDPWD","/old"]in
 let effects={A.Directory.cd_canonical=canonical;
  cd_environment=(fun()->emit"environment"[];!variables);cd_cwd=(fun()->emit"cwd"[];!cwd);
  resolve=(fun directory target->emit"resolve"[directory;target];match outcome with 2->raise Missing|3->raise Fault|_->1,"/resolved");
  directory=(fun _->emit"directory"[];outcome<>1);
  missing=(fun e->emit"classify missing"[error e];e=Missing);
  set_variable=(fun name value->emit"set variable"[name;value];variables:=(name,value)::List.remove_assoc name !variables);
  put_cwd=(fun value->emit"put cwd"[value];cwd:=value);
  cd_stdout=(fun text->response writemode"stdout"[text]());cd_stderr=(fun text->response writemode"stderr"[text]())}in
 let old=frozen_cd effects in
 let make()=if split then
  if frozen then(match F.cd_prepare old(A.cd_start canonical arguments)with
   |A.Cd_report plan->F.cd_output canonical old.cd_stdout old.cd_stderr plan|other->F.cd_resume old other)
  else(match A.cd_prepare effects(A.cd_start canonical arguments)with
   |A.Cd_report plan->A.cd_output canonical effects.cd_stdout effects.cd_stderr plan|other->A.cd_resume effects other)
 else if frozen then F.cd old arguments else A.cd effects arguments in
 drive make(fun()-> !cwd,!variables)
let same label old fresh=require label(old=fresh)
let ()=
 List.iter(fun split->List.iter(fun arguments->List.iter(fun readmode->List.iter(fun scriptmode->List.iter(fun writemode->
  List.iter(fun readerror->List.iter(fun returned->
   same"source helper replay"(source_case true split readmode scriptmode writemode readerror returned arguments)
    (source_case false split readmode scriptmode writemode readerror returned arguments)
  )[false;true])[false;true]) [0;3;5])[0;1;2;3;4;5])[0;1;2;3;4;5])
  [[];["/script"];["/script";"one";"two"];["tool"];["missing"]]) [false;true];
 List.iter(fun split->List.iter(fun args->List.iter(fun readerror->
  ignore(source_case true split 0 0 0 readerror false args);let length= !ordinal in
  for at=0 to length do List.iter(fun fault->
   same"source primitive fault boundary"(source_case ~at ~fault true split 0 0 0 readerror false args)
    (source_case ~at ~fault false split 0 0 0 readerror false args)
  )[Fault;Returned 7]done
 )[false;true])[[];["/script"];["/script";"arg"];["tool"]])[false;true];
 List.iter(fun split->List.iter(fun arguments->List.iter(fun outcome->List.iter(fun mode->
  same"cd helper replay"(cd_case true split outcome mode arguments)(cd_case false split outcome mode arguments)
 )[0;1;2;3;4;5])[0;1;2;3])[[];["-"];["/target"];["-L";"/file"];["missing"]])[false;true];
 List.iter(fun split->List.iter(fun arguments->List.iter(fun outcome->
  ignore(cd_case true split outcome 0 arguments);let length= !ordinal in
  for at=0 to length do List.iter(fun fault->
   same"resolve-only missing guard"(cd_case ~at ~fault true split outcome 0 arguments)(cd_case ~at ~fault false split outcome 0 arguments)
  )[Fault;Missing;Returned 7]done
 )[0;1;2])[[];["-"];["/target"]])[false;true];
 Printf.printf"PASS: %d source/directory frozen-adapter helper comparisons: direct/split execution, original map/bind scopes, return classification, narrow resolve guard, state restoration, provider faults, pending/cancel and dynamic context.\n" !count
