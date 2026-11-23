open Lwt.Infix
module O=Ocaml_shell_scope_reference
module N=Shell_scope_production
module T=Shell_scope_trace
module S=Shell_state
let checks=ref 0
let modes=ref 0
let pending:(unit->unit)Queue.t=Queue.create()
let pending_promises:unit Lwt.t list ref=ref[]
let response name args result=
 T.record name args;
 let finish()=T.record(name^" complete")[];result()in
 match !modes with
 |0->Lwt.return(finish())|1->raise(T.Fault(name^" invoke"))|2->Lwt.fail(T.Fault(name^" fail"))
 |mode->let promise,wake=Lwt.task()in
  Lwt.on_cancel promise(fun()->T.record(name^" canceled")[]);
  if mode<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then
    let result=try if mode=4 then Error(T.Fault(name^" reject"))else Ok(finish())with error->Error error in
    match result with Ok value->Lwt.wakeup wake value|Error error->Lwt.wakeup_exn wake error)pending;
  promise
let normalize=function
 |O.Return status|N.Return status->"Return:"^string_of_int status
 |O.Exit_shell status|N.Exit_shell status->"Exit:"^string_of_int status
 |O.Break status|N.Break status->"Break:"^string_of_int status
 |O.Continue status|N.Continue status->"Continue:"^string_of_int status
 |T.Fault name->"fault:"^name|error->Printexc.to_string error
let initial_environment=["A","one";"A","two";"EMPTY","";"Z","last"]
let run ?at ?(mode=0)?(mutation=0)?(locals=false)original arguments=
 T.reset ?at();modes:=mode;Queue.clear pending;
 Hashtbl.clear(Vfs.entries Vfs.root);
 let original_arguments=arguments in
 let expected_tail=let rec find=function []->None|("probe"::_ as tail)->Some tail|_::rest->find rest in find arguments in
 let async_errors=ref[]in let old_hook= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun error->async_errors:=normalize error::!async_errors);
 let world=ref None in
 let output name text=response name[text](fun()->())in
 let action ~cwd arguments ~stdin:_=
  T.record "body argument identity"[string_of_bool(Option.fold~none:true~some:(fun expected->expected==arguments)expected_tail)];
  response "body"(cwd::arguments)(fun()->Option.iter(fun mutate->mutate())!world;Some(7,"BODY\n","ERR\n"))in
 let snap,invoke,mutate=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action()in
  if locals then io.state<-S.with_locals io.state[["A",Some"saved"]];
  let saved=io.state.S.state_env in
  let snapshot()=let s=io.state in s.S.state_env,s.state_cwd,s.state_pos,s.state_locals,s.state_status,(s.state_errexit,s.state_nounset,s.state_xtrace,s.state_pipefail,s.state_cond),s.state_env==saved in
  let mutate event=match mutation,event with
   |1,"is assignment"->io.state<-S.with_env io.state["M","before-read"]
   |2,"assignment parts"->io.state<-S.with_cwd(S.with_env io.state["M","during-parse"])"/parse"
   |3,"stdout"->io.state<-S.with_env io.state["A","changed";"B","second"]
   |_->()in
  world:=Some(fun()->let s=io.state in T.record "body environment"(T.env s.S.state_env);io.state<-S.with_pos(S.with_cwd(S.with_env s["M","body"])"/body")["body-pos"]);
  snapshot,(fun()->O.command io arguments ~stdin:(fun()->Lwt.return""){O.o=output"stdout";e=output"stderr"}),mutate
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action()in
  if locals then io.state<-S.with_locals io.state[["A",Some"saved"]];
  let saved=io.state.S.state_env in
  let snapshot()=let s=io.state in s.S.state_env,s.state_cwd,s.state_pos,s.state_locals,s.state_status,(s.state_errexit,s.state_nounset,s.state_xtrace,s.state_pipefail,s.state_cond),s.state_env==saved in
  let mutate event=match mutation,event with
   |1,"is assignment"->io.state<-S.with_env io.state["M","before-read"]
   |2,"assignment parts"->io.state<-S.with_cwd(S.with_env io.state["M","during-parse"])"/parse"
   |3,"stdout"->io.state<-S.with_env io.state["A","changed";"B","second"]
   |_->()in
  world:=Some(fun()->let s=io.state in T.record "body environment"(T.env s.S.state_env);io.state<-S.with_pos(S.with_cwd(S.with_env s["M","body"])"/body")["body-pos"]);
  snapshot,(fun()->N.command io arguments ~stdin:(fun()->Lwt.return""){N.o=output"stdout";e=output"stderr"}),mutate in
 T.hook:=mutate;
 let result=try`Promise(Lwt.with_value T.context(Some 777)invoke)with error->`Thrown(normalize error)in
 let snapshot()=(match result with `Thrown error->`Thrown error|`Promise promise->match Lwt.state promise with Lwt.Return status->`Return status|Lwt.Fail error->`Fail(normalize error)|Lwt.Sleep->`Sleep),snap(),List.rev !T.events in
 let states=ref[snapshot()]in
 while not(Queue.is_empty pending)do let resolve=Queue.take pending in
  (try Lwt.with_value T.context(Some 999)resolve with error->async_errors:=normalize error::!async_errors);states:=snapshot()::!states done;
 (match result with `Promise promise when Lwt.is_sleeping promise->Lwt.with_value T.context(Some 555)(fun()->Lwt.cancel promise);states:=snapshot()::!states|_->());
 T.hook:=(fun _->());Lwt.async_exception_hook:=old_hook;ignore(Sys.opaque_identity original_arguments);List.rev !states,List.rev !async_errors
let check ?at ?mode ?mutation ?locals arguments=
 let before=run ?at ?mode ?mutation ?locals true arguments in let after=run ?at ?mode ?mutation ?locals false arguments in incr checks;
 if before<>after then begin Printf.eprintf "scope mismatch #%d args=%s fault=%s\n" !checks(String.concat"|"arguments)(match at with None->"none"|Some n->string_of_int n);
 let dump(states,errors)=List.iter(fun(result,(env,cwd,pos,_,_,_,same),events)->Printf.eprintf"%s cwd=%s env=%s pos=%s same=%b\n"(match result with`Thrown e->"throw:"^e|`Return n->"return:"^string_of_int n|`Fail e->"fail:"^e|`Sleep->"sleep")cwd(String.concat";"(T.env env))(String.concat","pos)same;
  List.iter(fun(name,args,scope)->Printf.eprintf"%s [%s] @%s\n"name(String.concat";"args)(Option.fold~none:"none"~some:string_of_int scope))events)states;List.iter(Printf.eprintf"async %s\n")errors in dump before;dump after;failwith"scope result/state/effect/phase changed"end
let inspect ?mutation ?locals arguments=
 for mode=0 to 5 do check ~mode ?mutation ?locals arguments done;
 let states,_=run true arguments in let _,_,events=List.hd(List.rev states)in
 for at=0 to List.length events do check ~at ?mutation ?locals arguments;check ~at ~mode:3 ?mutation ?locals arguments done
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] prepare_lifetime original scenario=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);
 let marker_a=ref 0 and marker_b=ref 0 in let wa=weak marker_a and wb=weak marker_b in
 let command_word=Bytes.to_string(Bytes.of_string("X="^String.make 65536 'v'))in let ww=weak command_word in
 let action ~cwd:_ _ ~stdin:_=if scenario=0||scenario=3 then fst(Lwt.task())else Lwt.return(Some(0,"out","err"))in
 let stdin=if scenario=0 then(fun()->incr marker_a;Lwt.return "")else(fun()->Lwt.return "")in
 let stdout=if scenario=1 then(fun text->marker_a:= !marker_a+String.length text;Lwt.return_unit)
  else if scenario=2 then(fun text->marker_a:= !marker_a+String.length text;fst(Lwt.task()))else(fun _->Lwt.return_unit)in
 let stderr=if scenario=1 then(fun text->marker_b:= !marker_b+String.length text;fst(Lwt.task()))else(fun _->Lwt.return_unit)in
 let arguments=if scenario=2 then["env"]else if scenario=3 then["env";command_word;"probe"]else["env";"probe"]in
 let promise=if original then let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action()in
  O.command io arguments ~stdin {O.o=stdout;e=stderr}
 else let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action()in
  N.command io arguments ~stdin {N.o=stdout;e=stderr}in
 T.events:=[];wa,wb,ww,promise
let lifetime_check()=
 for scenario=0 to 3 do
  let oa,ob,ow,op=prepare_lifetime true scenario and na,nb,nw,np=prepare_lifetime false scenario in
  Gc.full_major();Gc.full_major();let old=oa(),ob(),ow()and fresh=na(),nb(),nw()in
  if old<>fresh then begin let show(a,b,c)=Printf.sprintf"%b/%b/%b"a b c in
   Printf.eprintf"scope lifetime case%d old=%s new=%s\n"scenario(show old)(show fresh);failwith"environment scope retains providers/consumed words"end;
  if old<>(false,false,false)then begin let a,b,c=old in Printf.eprintf"original lifetime scenario%d=%b/%b/%b\n"scenario a b c;failwith"original scope lifetime probe lost sensitivity"end;
  Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
  if oa()||ob()||ow()||na()||nb()||nw()then failwith"scope retains data after cancellation";
  ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 done;
 Printf.printf "PASS: 4 raw-native/production stdin/output/consumed-assignment Weak lifetimes match.\n"
let[@inline never] prepare_print_lifetime original names=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);
 let input_marker=Bytes.create 2048 and error_marker=Bytes.create 2048 in
 let wi=weak input_marker and we=weak error_marker in
 let wo=ref(fun()->false)in
 let stdin()=ignore(Sys.opaque_identity input_marker);Lwt.return ""in
 let stdout _=fst(Lwt.task())in
 let stderr _=ignore(Sys.opaque_identity error_marker);Lwt.return_unit in
 let promise=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={O.o=stdout;e=stderr}in wo:=weak output;O.command io("printenv"::names)~stdin output
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={N.o=stdout;e=stderr}in wo:=weak output;N.command io("printenv"::names)~stdin output in
 T.events:=[];wi,we,!wo,promise
let print_lifetime_check()=
 List.iter(fun names->
  let oi,oe,oo,op=prepare_print_lifetime true names and ni,ne,no,np=prepare_print_lifetime false names in
  Gc.full_major();Gc.full_major();
  let old=oi(),oe(),oo()and fresh=ni(),ne(),no()in
  if old<>(false,true,true)then failwith"raw printenv lifetime probe lost sensitivity";
  if old<>fresh then failwith"printenv retains unused stdin or drops the shared output record";
  Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
  if oi()||oe()||oo()||ni()||ne()||no()then failwith"printenv retains providers after cancellation";
  ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 )[["A";"Z"];["A"]];
 Printf.printf "PASS: printenv fold drops unused stdin and retains the native output record only until cancellation.\n"
let[@inline never] callback_lifetime original arguments event=
 T.reset();let marker=Bytes.create 2048 in let wi=weak marker and observed=ref[]in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return ""in
 let alive_output=ref(fun()->false)and alive_io=ref(fun()->false)in
 T.hook:=(fun name->if name=event then begin Gc.full_major();Gc.full_major();observed:=(wi(),(!alive_output)(),(!alive_io)())::!observed end);
 let stdout _=Lwt.return_unit and stderr _=Lwt.return_unit in
 let promise=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  alive_io:=weak io;let output={O.o=stdout;e=stderr}in alive_output:=weak output;O.command io arguments ~stdin output
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  alive_io:=weak io;let output={N.o=stdout;e=stderr}in alive_output:=weak output;N.command io arguments ~stdin output in
 T.hook:=(fun _->());ignore(Sys.opaque_identity promise);List.rev !observed
let callback_lifetime_check()=
 List.iter(fun(arguments,event)->
  let before=callback_lifetime true arguments event and after=callback_lifetime false arguments event in
  if before=[]then failwith"scope synchronous callback lifetime probe did not run";
  if not(List.for_all(fun(input,output,io)->not input && output=(event="quote"||event="unlines") && io=(event<>"quote"&&event<>"unlines"))before)then
   failwith"raw synchronous callback lifetime probe lost sensitivity";
  if before<>after then begin
   let show values=String.concat","(List.map(fun(a,b,c)->Printf.sprintf"%b/%b/%b"a b c)values)in
   Printf.eprintf"callback lifetime %s@%s old=%s new=%s\n"(String.concat" "arguments)event(show before)(show after);
   failwith"scope synchronous callback provider lifetime changed"end
 )[["set"],"quote";["export"],"unlines";["set";"--";"a"],"set arguments";["export";"A=value"],"assign builtin"];
 Printf.printf"PASS: synchronous set/export formatting/assignment provider and output-record lifetimes match raw native.\n"
let[@inline never] environment_allocation_lifetime original=
 T.reset();let marker=Bytes.create 2048 in let alive_input=weak marker and observed=ref[]in
 let alive_io=ref(fun()->false)and alive_output=ref(fun()->false)in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return ""in
 let environment=List.init 30000(fun n->string_of_int n,String.make 256 'v')in
 Gc.full_major();let rendering=ref true in
 let alarm=Gc.create_alarm(fun()->if !rendering then observed:=(alive_input(),(!alive_io)(),(!alive_output)())::!observed)in
 let stdout _=rendering:=false;Lwt.return_unit and stderr _=Lwt.return_unit in
 let promise=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={O.o=stdout;e=stderr}in alive_io:=weak io;alive_output:=weak output;O.command io["env"]~stdin output
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={N.o=stdout;e=stderr}in alive_io:=weak io;alive_output:=weak output;N.command io["env"]~stdin output in
 Gc.delete_alarm alarm;ignore(Sys.opaque_identity promise);List.sort_uniq compare !observed
let environment_allocation_lifetime_check()=
 let settings=Gc.get()in
 Fun.protect ~finally:(fun()->Gc.set settings)(fun()->
  Gc.set{settings with minor_heap_size=4096;space_overhead=20};
  for _=1 to 3 do
   let before=environment_allocation_lifetime true and after=environment_allocation_lifetime false in
   if not(List.mem(false,false,true)before)then failwith"raw env rendering GC alarm did not observe terminal provider release";
   if before<>after then failwith"env rendering allocations retain state/input after the terminal decision"
  done);
 Printf.printf"PASS: 3 actual env rendering GC-alarm probes release input/IO and retain the output record at native allocation stages.\n"
let canonical_alias_check()=
 let run original=
  T.reset();Hashtbl.clear(Vfs.entries Vfs.root);
  let names=if original then O.shell_builtins else N.shell_builtins in
  let local=List.find((=)"local")names in let saved=Bytes.to_string(Bytes.of_string local)in
  Fun.protect ~finally:(fun()->Bytes.blit_string saved 0(Bytes.unsafe_of_string local)0(String.length saved))
   (fun()->Bytes.set(Bytes.unsafe_of_string local)0 'L';
    let output=ref []in let write text=output:=text::!output;Lwt.return_unit in
    if original then let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
     let status=Lwt_main.run(O.command io["local";"A=value"]~stdin:(fun()->Lwt.return ""){O.o=write;e=write})in status,io.state.S.state_env,!output
    else let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
     let status=Lwt_main.run(N.command io["local";"A=value"]~stdin:(fun()->Lwt.return ""){N.o=write;e=write})in status,io.state.S.state_env,!output)in
 if run true<>run false then failwith"public builtin-name mutation no longer controls local scope guard";
 let error original=
  T.reset();let observed=ref None in let write text=observed:=Some text;Lwt.return_unit in
  let invoke=if original then let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   fun()->O.command io["local"]~stdin:(fun()->Lwt.return ""){O.o=write;e=write}
  else let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   fun()->N.command io["local"]~stdin:(fun()->Lwt.return ""){N.o=write;e=write}in
  ignore(Lwt_main.run(invoke()));let text=Option.get !observed in let saved=Bytes.to_string(Bytes.of_string text)in
  Fun.protect ~finally:(fun()->Bytes.blit_string saved 0(Bytes.unsafe_of_string text)0(String.length saved))
   (fun()->Bytes.set(Bytes.unsafe_of_string text)0 'S';observed:=None;ignore(Lwt_main.run(invoke()));
    let next=Option.get !observed in if next!=text||next.[0]<>'S'then failwith"local diagnostic was copied or rebuilt")in
 error true;error false;
 Printf.printf "PASS: canonical builtin-name and repeated local-error message aliases match raw native.\n"
let allocation_check()=
 let measure original arguments environment cancel=
  T.reset();Hashtbl.clear(Vfs.entries Vfs.root);Gc.full_major();let before=Gc.allocated_bytes()in
  let action ~cwd:_ _ ~stdin:_=fst(Lwt.task())in
  let write _=Lwt.return_unit in
  let promise=if original then let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment ~action()in
   O.command io arguments ~stdin:(fun()->Lwt.return ""){O.o=write;e=write}
  else let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment ~action()in
   N.command io arguments ~stdin:(fun()->Lwt.return ""){N.o=write;e=write}in
  let bytes=Gc.allocated_bytes()-.before in if cancel then Lwt.cancel promise else ignore(Lwt_main.run promise);bytes in
 let huge=String.make(1024*1024)'x'in
 (* Ignored state must be retained for cleanup but never formatted/copied just
    to construct the command path or an unused display branch. *)
 let old=measure true["env";"-i";"probe"]["LARGE",huge]true in
 let fresh=measure false["env";"-i";"probe"]["LARGE",huge]true in
 if fresh>old*.2.+.65536. then failwith"temporary env eagerly copied/formatted ignored state";
 let old=measure true["export"]["LARGE",huge]false in
 let fresh=measure false["export"]["LARGE",huge]false in
 if fresh>old*.1.25+.65536. then failwith"export formatting large-value allocation regression";
 Printf.printf "PASS: ignored 1MiB environment stays unformatted; required export allocation stays within native-sized bounds.\n"
let ()=
 canonical_alias_check();lifetime_check();print_lifetime_check();callback_lifetime_check();environment_allocation_lifetime_check();allocation_check();
 List.iter inspect[
 ["export"];["export";"-p"];["export";"A=changed";"NEW=value"];["local";"A=value"];
 ["set"];["set";"--";"a";"b"];["set";"-eu"];["printenv"];["printenv";"A";"MISSING";"Z"];
 ["printenv";"";"-0"];["env"];["env";"-i"];["env";"-0"];["env";"-u";"-0"];
 ["env";"-u"];["env";"--unset"];["env";"--";"probe";"arg"];
 ["env";"-i";"A=1";"B=2"];["env";"-u";"A";"A+=replacement"];["env";"X=1";"probe";"arg"];
 ["env";"-i";"X=1";"probe"];["env";"X=1";"return";"4"]
 ];
 inspect ~locals:true["local";"A=value"];inspect ~mutation:1["env";"X=1";"probe"];
 inspect ~mutation:2["env";"X=1";"probe"];inspect ~mutation:3["printenv";"A";"B";"A"];
 check("env"::List.init 20000(fun _->"-i")@["probe"]);
 let rng=Random.State.make[|0x454e56;0x53434f50|]in
 let words=["-i";"-";"--ignore-environment";"-u";"--unset";"-0";"--";"A=1";"A+=two";"X=3";"probe";"arg";"";"A";"B"]in
 for _=1 to 300 do let args=List.init(Random.State.int rng 9)(fun _->List.nth words(Random.State.int rng(List.length words)))in
 check ~mode:(Random.State.int rng 5)("env"::args)done;
 Printf.printf "PASS: %d raw-native/actual-production environment state/effect/identity/fault/scope comparisons match.\n" !checks
