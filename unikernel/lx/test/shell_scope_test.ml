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
let seed_sources()=
 List.iter(fun(path,text)->Vfs.write_file path text)[
 "/scripts/plain","export FROM_SOURCE=1; return 7\n";
 "/scripts/positions","set -- body; export OTHER=body; return 9\n";
 "/scripts/body","probe argument\n";
 "/scripts/exit","exit 6\n";
 "/scripts/break","break 2\n";
 "/scripts/nested","source /scripts/positions inner; return 8\n";
 "/override","return 2\n";"/scripts/override","return 3\n";
 "/usr/bin/default","return 4\n";
 "/two/scripts/live","return 5\n";
 "/one/relative","return 6\n"];
 ignore(Vfs.mkdir_p "/scripts/directory");ignore(Vfs.mkdir_p "/late")
let run ?at ?(mode=0)?(mutation=0)?(locals=false)?(sources=false)?path ?env original arguments=
 T.reset ?at();modes:=mode;Queue.clear pending;
 Hashtbl.clear(Vfs.entries Vfs.root);
 if sources then seed_sources();
 let environment=Option.value ~default:(if sources then ("PATH",Option.value~default:"/scripts:/bin"path)::initial_environment else initial_environment)env in
 T.read_hook:=(fun native node->response "file read"[](fun()->match Lwt.state(native node)with Lwt.Return text->text|Lwt.Fail error->raise error|Lwt.Sleep->failwith"source fixture unexpectedly uses external I/O"));
 let original_arguments=arguments in
 let expected_tail=let rec find=function []->None|("probe"::_ as tail)->Some tail|_::rest->find rest in find arguments in
 let async_errors=ref[]in let old_hook= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun error->async_errors:=normalize error::!async_errors);
 let world=ref None in
 let output name text=response name[text](fun()->())in
 let action ~cwd arguments ~stdin:_=
  T.record "body argument identity"[string_of_bool(Option.fold~none:true~some:(fun expected->expected==arguments)expected_tail)];
  response "body"(cwd::arguments)(fun()->Option.iter(fun mutate->mutate())!world;Some(7,"BODY\n","ERR\n"))in
 let snap,invoke,mutate=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment ~action()in
  if sources then io.state<-S.with_pos io.state["initial";"positions"];
  if mutation=5 then io.state<-S.with_cwd io.state"/one";
  if locals then io.state<-S.with_locals io.state[["A",Some"saved"]];
  let saved=io.state.S.state_env in
  let snapshot()=let s=io.state in s.S.state_env,s.state_cwd,s.state_pos,s.state_locals,s.state_status,(s.state_errexit,s.state_nounset,s.state_xtrace,s.state_pipefail,s.state_cond),s.state_env==saved in
  let mutate event=match mutation,event with
   |1,"is assignment"->io.state<-S.with_env io.state["M","before-read"]
   |2,"assignment parts"->io.state<-S.with_cwd(S.with_env io.state["M","during-parse"])"/parse"
   |3,"stdout"->io.state<-S.with_env io.state["A","changed";"B","second"]
   |4,"file read complete"->io.state<-S.with_cwd(S.with_pos io.state["late-read"] )"/late"
   |5,"lookup"->(match !T.events with (_,[_;_;"missing/live"],_)::_->io.state<-S.with_cwd io.state"/two"|_->())
   |6,"resolve"->io.state<-S.with_cwd(S.with_env io.state["HOME","/late";"OLDPWD","/scripts"] )"/late"
   |7,"set variable done"->io.state<-S.with_cwd(S.with_pos io.state["setter-late"])"/setter"
   |8,"put cwd done"->io.state<-S.with_env io.state["LATE","cwd"]
   |10,"resolve"->raise(Vfs.Err 77)
   |11,"set variable"->raise(Vfs.Err 88)
   |12,"put cwd"->raise(Vfs.Err 89)
   |13,"stdout"->raise(Vfs.Err 90)
   |14,"stderr"->raise(Vfs.Err 91)
   |_->()in
  world:=Some(fun()->let s=io.state in T.record "body environment"(T.env s.S.state_env);io.state<-S.with_pos(S.with_cwd(S.with_env s["M","body"])"/body")["body-pos"]);
  snapshot,(fun()->O.command io arguments ~stdin:(fun()->Lwt.return""){O.o=output"stdout";e=output"stderr"}),mutate
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment ~action()in
  if sources then io.state<-S.with_pos io.state["initial";"positions"];
  if mutation=5 then io.state<-S.with_cwd io.state"/one";
  if locals then io.state<-S.with_locals io.state[["A",Some"saved"]];
  let saved=io.state.S.state_env in
  let snapshot()=let s=io.state in s.S.state_env,s.state_cwd,s.state_pos,s.state_locals,s.state_status,(s.state_errexit,s.state_nounset,s.state_xtrace,s.state_pipefail,s.state_cond),s.state_env==saved in
  let mutate event=match mutation,event with
   |1,"is assignment"->io.state<-S.with_env io.state["M","before-read"]
   |2,"assignment parts"->io.state<-S.with_cwd(S.with_env io.state["M","during-parse"])"/parse"
   |3,"stdout"->io.state<-S.with_env io.state["A","changed";"B","second"]
   |4,"file read complete"->io.state<-S.with_cwd(S.with_pos io.state["late-read"] )"/late"
   |5,"lookup"->(match !T.events with (_,[_;_;"missing/live"],_)::_->io.state<-S.with_cwd io.state"/two"|_->())
   |6,"resolve"->io.state<-S.with_cwd(S.with_env io.state["HOME","/late";"OLDPWD","/scripts"] )"/late"
   |7,"set variable done"->io.state<-S.with_cwd(S.with_pos io.state["setter-late"])"/setter"
   |8,"put cwd done"->io.state<-S.with_env io.state["LATE","cwd"]
   |10,"resolve"->raise(Vfs.Err 77)
   |11,"set variable"->raise(Vfs.Err 88)
   |12,"put cwd"->raise(Vfs.Err 89)
   |13,"stdout"->raise(Vfs.Err 90)
   |14,"stderr"->raise(Vfs.Err 91)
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
let check ?at ?mode ?mutation ?locals ?sources ?path ?env arguments=
 let before=run ?at ?mode ?mutation ?locals ?sources ?path ?env true arguments in let after=run ?at ?mode ?mutation ?locals ?sources ?path ?env false arguments in incr checks;
 if before<>after then begin Printf.eprintf "scope mismatch #%d args=%s fault=%s\n" !checks(String.concat"|"arguments)(match at with None->"none"|Some n->string_of_int n);
 let dump(states,errors)=List.iter(fun(result,(env,cwd,pos,_,_,_,same),events)->Printf.eprintf"%s cwd=%s env=%s pos=%s same=%b\n"(match result with`Thrown e->"throw:"^e|`Return n->"return:"^string_of_int n|`Fail e->"fail:"^e|`Sleep->"sleep")cwd(String.concat";"(T.env env))(String.concat","pos)same;
  List.iter(fun(name,args,scope)->Printf.eprintf"%s [%s] @%s\n"name(String.concat";"args)(Option.fold~none:"none"~some:string_of_int scope))events)states;List.iter(Printf.eprintf"async %s\n")errors in dump before;dump after;failwith"scope result/state/effect/phase changed"end
let inspect ?mutation ?locals ?sources ?path ?env arguments=
 for mode=0 to 5 do check ~mode ?mutation ?locals ?sources ?path ?env arguments done;
 let states,_=run ?mutation ?locals ?sources ?path ?env true arguments in let _,_,events=List.hd(List.rev states)in
 for at=0 to List.length events do check ~at ?mutation ?locals ?sources ?path ?env arguments;check ~at ~mode:3 ?mutation ?locals ?sources ?path ?env arguments done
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
  let expected=if Sys.backend_type=Sys.Bytecode then true,true,true
   else false,(event="quote"||event="unlines"||event="string byte"),(event<>"quote"&&event<>"unlines")in
  if not(List.for_all((=)expected)before)then
   failwith"raw synchronous callback lifetime probe lost sensitivity";
  if before<>after then begin
   let show values=String.concat","(List.map(fun(a,b,c)->Printf.sprintf"%b/%b/%b"a b c)values)in
   Printf.eprintf"callback lifetime %s@%s old=%s new=%s\n"(String.concat" "arguments)event(show before)(show after);
   failwith"scope synchronous callback provider lifetime changed"end
 )[["printenv";"A"],"string byte";["printenv";"A";"Z"],"string byte";["printenv";"-0"],"string byte";["set"],"quote";["export"],"unlines";["set";"--";"a"],"set arguments";["export";"A=value"],"assign builtin"];
 Printf.printf"PASS: synchronous set/export formatting/assignment provider and output-record lifetimes match raw native.\n"
let environment_pair_snapshot_check()=
 let run original replace=
  T.reset();let entry=Bytes.to_string(Bytes.of_string"A"),Bytes.to_string(Bytes.of_string"one")in
  let output=ref""in let write text=output:=text;Lwt.return_unit in
  T.hook:=(fun name->if name="quote"then if replace then begin Obj.set_field(Obj.repr entry)0(Obj.repr"CHANGED");Obj.set_field(Obj.repr entry)1(Obj.repr"changed")end else begin Bytes.set(Bytes.unsafe_of_string(fst entry))0 'B';Bytes.set(Bytes.unsafe_of_string(snd entry))0 't'end);
  let status=if original then
   let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[entry]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   Lwt_main.run(O.command io["set"]~stdin:(fun()->Lwt.return""){O.o=write;e=write})
  else
   let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[entry]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   Lwt_main.run(N.command io["set"]~stdin:(fun()->Lwt.return""){N.o=write;e=write})in
  T.hook:=(fun _->());status,!output,fst entry,snd entry in
 List.iter(fun replace->let before=run true replace and after=run false replace in
 let expected=if replace then(0,"A=one\n","CHANGED","changed")else(0,"B=tne\n","B","tne")in
 if before<>expected then failwith"raw borrowed pair snapshot mutation probe lost sensitivity";
 if before<>after then begin
  let show(status,text,key,value)=Printf.sprintf"%d:%S:%S:%S"status text key value in
  Printf.eprintf"pair snapshot replace=%b old=%s Source=%s\n"replace(show before)(show after);
  failwith"environment mapper reread borrowed fields or copied their strings before quote callback"end)[false;true];
 Printf.printf"PASS: set snapshots borrowed environment pair fields before quote callbacks mutate them.\n"
let[@inline never] environment_allocation_lifetime original=
 T.reset();let marker=Bytes.create 2048 in let alive_input=weak marker and observed=ref[]in
 let alive_io=ref(fun()->false)and alive_output=ref(fun()->false)in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return ""in
 (* Keep the 7.68 MB format workload and bound the list allocated by preparation.
    The alarm should sample rendering of the long values once the terminal branch runs. *)
 let environment=List.init 8000(fun n->string_of_int n,String.make 960 'v')in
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
   let terminal=if Sys.backend_type=Sys.Bytecode then true,true,true else false,false,true in
   if not(List.mem terminal before)then failwith"raw env rendering GC alarm did not observe terminal provider release";
   if before<>after then begin
    let states values=String.concat "/" (List.map(fun (input,io,output)->
      Printf.sprintf "%b,%b,%b" input io output)values) in
    failwith(Printf.sprintf "env rendering allocation lifetimes differ, original=%s Source=%s" (states before) (states after))
   end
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
let source_alias_check()=
 let run original=
  T.reset();Hashtbl.clear(Vfs.entries Vfs.root);Vfs.write_file "/x/alias" "return 11\n";
  let names=if original then O.shell_builtins else N.shell_builtins in
  let dot=List.find((=)".")names in let saved=dot.[0]in
  Fun.protect ~finally:(fun()->Bytes.set(Bytes.unsafe_of_string dot)0 saved)(fun()->
   Bytes.set(Bytes.unsafe_of_string dot)0 'x';
   let output _=Lwt.return_unit in
   if original then let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["PATH",""]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
    Lwt_main.run(O.command io["source";"alias"]~stdin:(fun()->Lwt.return ""){O.o=output;e=output})
   else let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["PATH",""]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
    Lwt_main.run(N.command io["source";"alias"]~stdin:(fun()->Lwt.return ""){N.o=output;e=output}))in
 let old=run true and fresh=run false in
 let expected=if Sys.backend_type=Sys.Bytecode then 1 else 11 in
 if old<>expected then failwith"dot-name alias probe lost backend-specific pool-sharing sensitivity";
 if fresh<>old then failwith"empty PATH segment lost the backend-specific public dot-name string alias";
 Printf.printf"PASS: empty PATH component retains the raw public dot-name alias.\n"
let[@inline never] prepare_source_lifetime original stage positions=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);Vfs.write_file "/scripts/life" "placeholder";
 let marker=Bytes.create 2048 in let wi=weak marker in
 let filename=Bytes.to_string(Bytes.of_string "/scripts/life")in let wf=weak filename in
 let text=Bytes.to_string(Bytes.of_string "probe\n")in let wt=weak text in
 let wio=ref(fun()->false)and wo=ref(fun()->false)in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return ""in
 let stdout _=if stage=3 then fst(Lwt.task())else Lwt.return_unit in
 let stderr _=if stage=2 then fst(Lwt.task())else Lwt.return_unit in
 let action ~cwd:_ _ ~stdin:_=if stage=1 then fst(Lwt.task())else Lwt.return(Some(0,"OUT","ERR"))in
 T.read_hook:=(if stage=0 then(fun _ _->fst(Lwt.task()))else(fun _ _->Lwt.return text));
 let arguments=["source";filename]@(if positions then["ARG"]else[])in
 let promise=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action()in
  let output={O.o=stdout;e=stderr}in wio:=weak io;wo:=weak output;O.command io arguments ~stdin output
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:initial_environment ~action()in
  let output={N.o=stdout;e=stderr}in wio:=weak io;wo:=weak output;N.command io arguments ~stdin output in
 T.events:=[];T.read_hook:=(fun native node->native node);Hashtbl.clear(Vfs.entries Vfs.root);
 wi,!wio,!wo,wf,wt,promise
let source_lifetime_check()=
 List.iter(fun positions->for stage=0 to 3 do
  let oi,os,oo,ofn,ot,op=prepare_source_lifetime true stage positions
  and ni,ns,no,nfn,nt,np=prepare_source_lifetime false stage positions in
  Gc.full_major();Gc.full_major();
  let old=oi(),os(),oo(),ofn(),ot()and fresh=ni(),ns(),no(),nfn(),nt()in
  let expected=if stage=0 then true,true,true,true,false else true,true,true,false,false in
  if old<>expected then begin
   let a,b,c,d,e=old in Printf.eprintf"raw source stage%d=%b/%b/%b/%b/%b\n"stage a b c d e;
   failwith"raw source lifetime probe lost sensitivity"end;
  if old<>fresh then begin
   let show(a,b,c,d,e)=Printf.sprintf"%b/%b/%b/%b/%b"a b c d e in
   Printf.eprintf"source lifetime stage%d args=%b old=%s new=%s\n"stage positions(show old)(show fresh);
   failwith"source read/body/output retains different providers or borrowed words"end;
  if not(os())then failwith"raw source finalizer IO lifetime probe lost sensitivity";
  Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
  if oi()||os()||oo()||ofn()||ot()||ni()||ns()||no()||nfn()||nt()then failwith"source retains providers/words after cancellation";
  ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 done)[false;true];
 Printf.printf"PASS: 8 source read/body/output Weak stages preserve IO/provider/word/text lifetimes and cancellation.\n"
let source_position_identity_check()=
 let run original late=
  T.reset();modes:=0;Hashtbl.clear(Vfs.entries Vfs.root);Vfs.write_file "/body" "probe\n";
  let saved=List.init 3(fun n->string_of_int n)and arguments=List.init 20000(fun n->string_of_int n)in
  let late_saved=List.init 2(fun n->"late"^string_of_int n)in
  let inspect=ref(fun()->false)in
  let action ~cwd:_ _ ~stdin:_=if not(!inspect())then failwith"source copied or replaced the borrowed positional tail";Lwt.return(Some(0,"",""))in
  let output _=Lwt.return_unit in
  let result=if original then
   let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in
   io.state<-S.with_pos io.state saved;inspect:=(fun()->io.state.S.state_pos==arguments);
   T.hook:=(fun name->if late&&name="resolve"then io.state<-S.with_pos io.state late_saved);
   let status=Lwt_main.run(O.command io("source"::"/body"::arguments)~stdin:(fun()->Lwt.return ""){O.o=output;e=output})in
   status,io.state.S.state_pos==(if late then late_saved else saved)
  else
   let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in
   io.state<-S.with_pos io.state saved;inspect:=(fun()->io.state.S.state_pos==arguments);
   T.hook:=(fun name->if late&&name="resolve"then io.state<-S.with_pos io.state late_saved);
   let status=Lwt_main.run(N.command io("source"::"/body"::arguments)~stdin:(fun()->Lwt.return ""){N.o=output;e=output})in
   status,io.state.S.state_pos==(if late then late_saved else saved)in
  T.hook:=(fun _->());result in
 List.iter(fun late->if run true late<>(0,true)||run false late<>(0,true)then failwith"source cleanup failed to restore the exact live saved positional list")[false;true];
 Printf.printf"PASS: source borrows 20k positional arguments and restores the exact late-read snapshot.\n"
let[@inline never] prepare_cd_lifetime original scenario=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);seed_sources();
 let marker=Bytes.create 2048 in let wi=weak marker and ws=ref(fun()->false)and wo=ref(fun()->false)and wm=ref(fun()->false)in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return ""in
 let target=Bytes.to_string(Bytes.of_string(if scenario=0 then "-"else if scenario=1 then "/scripts/plain"else "/missing"))in let wt=weak target in
 let output text=wm:=weak text;fst(Lwt.task())in
 let promise=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["OLDPWD","/scripts"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={O.o=output;e=output}in ws:=weak io;wo:=weak out;O.command io["cd";target]~stdin out
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["OLDPWD","/scripts"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={N.o=output;e=output}in ws:=weak io;wo:=weak out;N.command io["cd";target]~stdin out in
 T.events:=[];wi,!ws,!wo,wt,!wm,promise
let cd_lifetime_check()=
 for scenario=0 to 2 do
  let oi,os,oo,ot,om,op=prepare_cd_lifetime true scenario and ni,ns,no,nt,nm,np=prepare_cd_lifetime false scenario in
  Gc.full_major();Gc.full_major();
  let old=oi(),os(),oo(),ot(),om()and fresh=ni(),ns(),no(),nt(),nm()in
  if old<>(false,false,false,false,false)then failwith"raw cd terminal lifetime probe lost sensitivity";
  if old<>fresh then failwith"cd output map retains state/input/output/target/message after native release";
  Lwt.cancel op;Lwt.cancel np;ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 done;
 Printf.printf"PASS: cd back/error output maps release IO/providers/target/message at the native stage.\n"
let cd_alias_check()=
 let run original=
  T.reset();Hashtbl.clear(Vfs.entries Vfs.root);seed_sources();let output _=Lwt.return_unit in
  let invoke,get=if original then
   let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   ignore(Lwt_main.run(O.run io["true"]));
   (fun arguments->Lwt_main.run(O.command io arguments~stdin:(fun()->Lwt.return ""){O.o=output;e=output})),(fun()->io.state)
  else
   let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   ignore(Lwt_main.run(N.run io["true"]));
   (fun arguments->Lwt_main.run(N.command io arguments~stdin:(fun()->Lwt.return ""){N.o=output;e=output})),(fun()->io.state)in
  let pwd=fst(List.find(fun(key,_)->key="PWD")(get()).S.state_env)in
  Fun.protect ~finally:(fun()->Bytes.set(Bytes.unsafe_of_string pwd)0 'P')(fun()->
   Bytes.set(Bytes.unsafe_of_string pwd)0 'Q';
   if invoke["cd";"/scripts"]<>0 then failwith"cd alias setup failed";
   let oldpwd=fst(List.find(fun(key,_)->key="OLDPWD")(get()).S.state_env)in
   Fun.protect ~finally:(fun()->Bytes.set(Bytes.unsafe_of_string oldpwd)0 'O')(fun()->
    Bytes.set(Bytes.unsafe_of_string oldpwd)0 'X';
    let status=invoke["cd";"-"]in let state=get()in
    status,state.S.state_cwd,List.assoc_opt "QWD"state.state_env,List.assoc_opt "XLDPWD"state.state_env))in
 let before=run true and after=run false in
 let expected=if Sys.backend_type=Sys.Bytecode then 0,"/scripts",Some"/",Some"/scripts" else 0,"/",Some"/",Some"/scripts"in
 if before<>expected then failwith"cd alias probe lost backend-specific pool-sharing sensitivity";
 if before<>after then failwith"cd lost backend-specific public PWD/OLDPWD key aliases";
 Printf.printf"PASS: cd shares PWD with public Shell.run and preserves the observable OLDPWD key alias.\n"
let cd_allocation_check()=
 let ignored="-"^String.make(8*1024*1024)'L'in
 let measure original=
  T.reset();Hashtbl.clear(Vfs.entries Vfs.root);seed_sources();let output _=Lwt.return_unit in
  let invoke=if original then
   let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   fun()->O.command io["cd";"/scripts";ignored]~stdin:(fun()->Lwt.return ""){O.o=output;e=output}
  else
   let io=N.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   fun()->N.command io["cd";"/scripts";ignored]~stdin:(fun()->Lwt.return ""){N.o=output;e=output}in
  Gc.full_major();let before=Gc.allocated_bytes()in ignore(invoke());Gc.allocated_bytes()-.before in
 let old=measure true and fresh=measure false in
 if fresh>old*.2.+.65536. then failwith"cd flag filtering copied an ignored 8MiB argument";
 Printf.printf"PASS: cd leaves the ignored 8MiB flag-prefix operand unallocated.\n"
let ()=
 if Array.exists((=)"--literal-aliases")Sys.argv then begin canonical_alias_check();source_alias_check();cd_alias_check();Printf.printf"PASS: native/backend raw literal alias comparisons match.\n";exit 0 end;
 canonical_alias_check();lifetime_check();print_lifetime_check();callback_lifetime_check();environment_pair_snapshot_check();environment_allocation_lifetime_check();allocation_check();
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
 source_alias_check();source_lifetime_check();source_position_identity_check();
 cd_alias_check();cd_lifetime_check();cd_allocation_check();
 List.iter(inspect ~sources:true)[
 ["source"];["."];["source";"/scripts/plain"];[".";"/scripts/plain"];
 ["source";"plain"];["source";"override"];["source";"missing"];
 ["source";"scripts/plain"];["source";"/scripts/directory"];
 ["source";"positions";"a";"b"];["source";"body";"arg"];
 ["source";"exit";"arg"];["source";"break";"arg"];
 ["source";"nested";"outer"]];
 inspect ~sources:true ~mutation:4["source";"positions";"arg"];
 inspect ~sources:true ~mutation:4["source";"positions"];
 inspect ~sources:true ~env:initial_environment["source";"default"];
 inspect ~sources:true ~path:"/missing:/scripts"["source";"plain"];
 inspect ~sources:true ~path:""["source";"override"];
 inspect ~sources:true ~path:"/missing"["source";"plain"];
 inspect ~sources:true ~path:"missing:scripts" ~mutation:5["source";"live"];
 let filenames=["plain";"positions";"body";"exit";"break";"nested";"override";"missing";"/scripts/directory";"/scripts/plain"]in
 for _=1 to 200 do
  let filename=List.nth filenames(Random.State.int rng(List.length filenames))in
  let rest=List.init(Random.State.int rng 5)(fun _->List.nth words(Random.State.int rng(List.length words)))in
  check ~sources:true ~mode:(Random.State.int rng 6)("source"::filename::rest)
 done;
 List.iter(inspect ~sources:true)[["cd"];["cd";"/scripts"];["cd";"-"];["cd";"-";"extra"];["cd";"--"];["cd";"--";"--"];["cd";"-L";"-P";"-e";"-@";"/scripts"];["cd";"/scripts/plain"];["cd";"missing"];["cd";"/scripts";"ignored"]];
 List.iter(fun env->inspect ~sources:true ~env["cd"];inspect ~sources:true ~env["cd";"-"])[
 ["HOME","/scripts";"OLDPWD","/late"];["HOME","/scripts/plain"];["HOME","/missing"];
 ["HOME","/late";"HOME","/missing";"OLDPWD","/scripts";"OLDPWD","/missing"]];
 List.iter(fun mutation->inspect ~sources:true ~mutation["cd";"/scripts"])[6;7;8;10;11;12];
 inspect ~sources:true ~mutation:13["cd";"-"];
 inspect ~sources:true ~mutation:14["cd";"missing"];
 check ~sources:true("cd"::List.init 20000(fun _->"-L")@["/scripts"]);
 let cd_words=["-L";"-P";"-e";"-@";"--";"-";"";"/scripts";"/scripts/plain";"missing";"ignored"]in
 for _=1 to 200 do
  let rest=List.init(Random.State.int rng 6)(fun _->List.nth cd_words(Random.State.int rng(List.length cd_words)))in
  check ~sources:true ~mode:(Random.State.int rng 6)("cd"::rest)
 done;
 Printf.printf "PASS: %d raw-native/actual-production environment state/effect/identity/fault/scope comparisons match.\n" !checks
