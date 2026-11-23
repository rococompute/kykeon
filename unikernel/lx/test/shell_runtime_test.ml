module O=Ocaml_shell_runtime_reference
module A=Shell_runtime
module S=Shell
exception Harness_failure of string
exception Shared_fault
let token=Shared_fault
let checked=ref 0
let key=Lwt.new_key()
let events=ref[]
let serial=ref 0
let fault=ref None
let hook=ref(fun (_:string)->())
let emit name args=events:=(name,args,Lwt.get key):: !events;let at= !serial in incr serial;
 if !fault=Some at then raise token;!hook name
let show error=match error with Harness_failure _->raise error|_->Printexc.to_string error,error==token
let state promise=match Lwt.state promise with Lwt.Return value->`Return value|Lwt.Fail error->`Fail(show error)|Lwt.Sleep->`Sleep
type mode=Value|Throw|Reject|Later|Later_reject|Pending
let modes=ref[]
let wakes:(unit->unit)list ref=ref[]
let invoke name args value=
 emit name args;
 match Option.value ~default:Value(List.assoc_opt name !modes)with
 |Value->Lwt.return(value())|Throw->raise token|Reject->Lwt.fail token
 |Later|Later_reject|Pending as mode->
  let promise,resolver=Lwt.task()in Lwt.on_cancel promise(fun()->emit("cancel "^name)[]);
  if mode<>Pending then wakes:= !wakes@[fun()->
   if Lwt.is_sleeping promise then begin
    let value=try emit("complete "^name)[];if mode=Later_reject then Error token else Ok(value())with error->Error error in
    match value with Ok value->Lwt.wakeup resolver value|Error error->Lwt.wakeup_exn resolver error end];promise
let run ?at ?(configured=[]) ?(facade=false) ?(input=false) ?(mutate=false) original piped spawn_present spawn_result action_result args=
 events:=[];serial:=0;fault:=at;modes:=configured;wakes:=[];hook:=(fun _->());
 let old_async= !Lwt.async_exception_hook and async=ref[]in Lwt.async_exception_hook:=(fun error->async:=show error:: !async);
 let io_slot=ref None in
 let raw_stdin()=invoke "input"[](fun()->"input bytes")in
 let out:Shell.out={o=(fun text->invoke "stdout"[text](fun()->()));e=(fun text->invoke "stderr"[text](fun()->()))}in
 let action ~cwd given ~stdin=
  emit "action aliases"[string_of_bool(given==args);string_of_bool(stdin==raw_stdin)];
  let promise=invoke "action"[cwd](fun()->action_result)in
  if input then Lwt.bind promise(fun result->Lwt.map(fun _->result)(stdin()))else promise in
 let spawn ~cwd ~env given ~stdin ~out:_ ~err:_=
  emit "spawn aliases"[string_of_bool(given==args);string_of_bool(env== (match !io_slot with Some io->io|None->raise(Harness_failure "missing IO driver slot")).Shell.state.Shell.State.state_env);
   (match stdin with None->"none"|Some input->string_of_bool(input==raw_stdin))];
  invoke "spawn"[cwd](fun()->spawn_result)in
 let io=Shell.make_io ?spawn:(if spawn_present then Some spawn else None)
  ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/before"~env:["E","before"]~action()in
 io.piped<-piped;io_slot:=Some io;
 hook:=(fun name->if mutate&&(name="spawn"||name="complete spawn")then begin
  io.state<-Shell.State.with_cwd io.state "/after";io.state<-Shell.State.with_env io.state["E","after"];io.piped<-not piped end);
 O.sleep:=(if facade then(fun duration->invoke "timer"[Int64.to_string duration](fun()->()))else O.Native_sleep.ns);
 let invoke()=if original then O.external_ io args ~stdin:raw_stdin out
  else if facade then A.external_with {Shell.runtime_external_native with A.ExternalBindings.wrap=A.prompt_input(fun duration->(!O.sleep)duration)Shell.runtime_input_empty}io out args raw_stdin
  else Shell.external_ io args ~stdin:raw_stdin out in
 let call=Lwt.with_value key(Some 41)(fun()->try `Promise(invoke())with error->`Throw(show error))in
 let snapshot()=(match call with `Promise promise->`Promise(state promise)|`Throw error->`Throw error),List.rev !events,
  io.state.Shell.State.state_cwd,io.state.Shell.State.state_env,io.piped in
 let observed=ref[snapshot()]in
 Lwt.with_value key(Some 99)(fun()->let rec wake()=match !wakes with []->()|next::rest->wakes:=rest;
  (try next()with error->async:=show error:: !async);observed:=snapshot():: !observed;wake()in wake());
 Lwt.with_value key(Some 73)(fun()->match call with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());
 observed:=snapshot():: !observed;
 hook:=(fun _->());io_slot:=None;O.sleep:=O.Native_sleep.ns;Lwt.async_exception_hook:=old_async;
 List.rev !observed,List.rev !async
let compare ?at ?configured ?facade ?input ?mutate piped spawn_present spawn_result action_result args=
 let expected=run ?at ?configured ?facade ?input ?mutate true piped spawn_present spawn_result action_result args in
 let actual=run ?at ?configured ?facade ?input ?mutate false piped spawn_present spawn_result action_result args in
 incr checked;if expected<>actual then begin
 Printf.eprintf "runtime mismatch #%d fault%s\n" !checked(match at with None->"none"|Some n->string_of_int n);
 let dump(label,(snapshots,async))=Printf.eprintf "%s\n"label;List.iter(fun(status,events,cwd,_,piped)->
  Printf.eprintf "status %s cwd%S piped%b\n"(match status with `Throw _->"throw"|`Promise(`Fail _)->"fail"|`Promise `Sleep->"sleep"|_->"return")cwd piped;
  List.iter(fun(n,args,context)->Printf.eprintf "%s %s ctx%s\n"n(String.concat","args)(match context with None->"none"|Some n->string_of_int n))events)snapshots;
 List.iter(fun(e,_)->Printf.eprintf "async %s\n"e)async in dump("old",expected);dump("Source",actual);failwith "external runtime differs"end;
 let snapshots,_=expected in let _,events,_,_,_=List.hd(List.rev snapshots)in List.length events
let inspect ?configured ?facade ?input ?mutate piped spawn_present spawn_result action_result args=
 let count=compare ?configured ?facade ?input ?mutate piped spawn_present spawn_result action_result args in
 for at=0 to count do ignore(compare ~at ?configured ?facade ?input ?mutate piped spawn_present spawn_result action_result args)done
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] prepare_lifetime original stage=
 let parked,_=Lwt.task()in
 let args=List.init 2(fun i->if i=0 then Bytes.to_string(Bytes.of_string "program")else Bytes.to_string(Bytes.make 2048 'x'))in
 let input_token=Bytes.create 2048 in let stdin()=ignore(Sys.opaque_identity input_token);Lwt.return ""in
 let out:Shell.out={o=(fun _->if stage=2 then parked else Lwt.return_unit);e=(fun _->if stage=3 then parked else Lwt.return_unit)}in
 let spawn ~cwd:_ ~env:_ _ ~stdin:_ ~out:_ ~err:_=if stage=0 then Lwt.map(fun()->None)parked else Lwt.return_none in
 let action ~cwd:_ _ ~stdin:_=if stage=1 then Lwt.map(fun()->Some(7,"out","err"))parked else Lwt.return_some(7,"out","err")in
 let io=Shell.make_io ~spawn ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in io.piped<-true;
 let wi=weak io and wa=weak args and wn=weak stdin and wo=weak out in
 let promise=if original then O.external_ io args ~stdin out else Shell.external_ io args ~stdin out in
 wi,wa,wn,wo,promise
let lifetime_check()=
 List.iter(fun stage->let oi,oa,on,oo,op=prepare_lifetime true stage and ni,na,nn,no,np=prepare_lifetime false stage in
 Gc.full_major();Gc.full_major();let old=oi(),oa(),on(),oo()and current=ni(),na(),nn(),no()in
 let expected=match stage with 0->true,true,true,true|1->false,true,false,true|2->false,false,false,true|_->false,false,false,false in
 if old<>expected then failwith "original external lifetime probe lost sensitivity";
 if old<>current then begin let show(a,b,c,d)=Printf.sprintf "%b,%b,%b,%b"a b c d in
 Printf.eprintf "runtime lifetime stage%d old%s new%s\n"stage(show old)(show current);failwith "external runtime lifetime differs"end;
 Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
 if oi()||oa()||on()||oo()||ni()||na()||nn()||no()then failwith "external retains state after cancel";
 ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 )[0;1;2;3];Printf.printf "PASS: 4 actual public external pending/cancelled IO/argv/input/output Weak comparisons match frozen original.\n%!"
let prompt_contracts()=
 List.iter(fun original->
  List.iter(fun promise->
   let sleep _=raise(Harness_failure "settled input started a timer")in O.sleep:=sleep;
   let found=if original then O.prompt_input(fun()->promise)()else A.prompt_input sleep Shell.runtime_input_empty(fun()->promise)()in
   if found!=promise then failwith "settled input promise identity changed"
  )[Lwt.return "ready";Lwt.fail token];
  let durations=ref[]in
  let sleep duration=durations:=duration:: !durations;fst(Lwt.task())in O.sleep:=sleep;
  for _=1 to 2 do
   let input,_=Lwt.task()in
   let result=if original then O.prompt_input(fun()->input)()else A.prompt_input sleep Shell.runtime_input_empty(fun()->input)()in
   Lwt.cancel result
  done;
  (match !durations with [a;b]->if a<>200_000_000L||b<>a||a!=b then failwith "timer duration/shared box changed"|_->failwith "timer invocation count changed");
  O.sleep:=O.Native_sleep.ns
 )[true;false];
 Printf.printf "PASS: prompt input keeps settled promise identities and original shared 200ms timer duration.\n%!"
let resources()=
 let args=List.init 1000000(fun i->if i=0 then Bytes.to_string(Bytes.make(8*1024*1024)'x')else "arg")in
 List.iter(fun original->
 let spawn ~cwd:_ ~env:_ supplied ~stdin:_ ~out:_ ~err:_=if supplied!=args then failwith "large argument spine copied";Lwt.return_some 0 in
 let io=Shell.make_io ~spawn ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->assert false)()in
 let out:Shell.out={o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let before=Gc.allocated_bytes()in
 let result=if original then O.external_ io args ~stdin:Cmd.no_input out else Shell.external_ io args ~stdin:Cmd.no_input out in
 let amount=Gc.allocated_bytes()-.before in
 if state result<>`Return 0||amount>65536. then failwith "external wrapper traversed/copied large argv";
 Printf.printf "external %s: 1M arguments/8MiB first word, %.0f bytes allocated\n%!"(if original then "old"else "Source")amount
 )[true;false]
let ()=
 lifetime_check();prompt_contracts();if Array.length Sys.argv>1 then exit 0;
 List.iter(fun piped->List.iter(fun present->List.iter(fun spawn->List.iter(fun result->List.iter(fun args->
 inspect piped present spawn result args;
 inspect ~mutate:true piped present spawn result args
 )[[];["tool"];["tool";"arg"]])[None;Some(7,"output","errors");Some(min_int,"","")])[None;Some 0;Some max_int])[false;true])[false;true];
 resources();
 let modes=[Value;Throw;Reject;Later;Later_reject;Pending]in
 List.iter(fun name->List.iter(fun mode->List.iter(fun piped->
 inspect ~configured:[name,mode]~mutate:true piped true None(Some(3,"out","err"))["tool"];
 inspect ~configured:[name,mode]piped false None None["tool"]
 )[false;true])modes)["spawn";"action";"stdout";"stderr"];
 List.iter(fun input_mode->List.iter(fun timer_mode->List.iter(fun piped->
 inspect ~facade:true ~input:true ~configured:["input",input_mode;"timer",timer_mode]piped false None(Some(3,"out","err"))["tool"]
 )[false;true])modes)modes;
 Printf.printf "PASS: %d external runtime result/field/input-race/output/identity/context/cancellation/fault comparisons match frozen OCaml.\n%!" !checked

let ()=
 let module P=Shell_runtime in
 List.iter(fun duration->
  let run generated=
   let observed=ref None in
   let sleep value=observed:=Some value;Lwt.return_unit in
   let empty timer=Lwt.map(fun()->"empty")timer in
   let action=P.Input_sleep(duration,fun timer->P.Input_empty(timer,fun pending->P.Input_return pending))in
   let value=if generated then Soma_effect.export(A.prompt_program sleep empty action)
    else Ocaml_shell_runtime_adapter_reference.prompt sleep empty action in
   state value,Option.get !observed in
  let expected,timer=run false in let actual,converted=run true in
  if actual<>expected||converted<>timer||converted<>Int64.of_int duration then failwith"signed prompt timer conversion changed"
 )[min_int;max_int;-1;0;1;200000000;200000001];
 let promise=Lwt.return"borrowed"in
 let sleep _=raise(Harness_failure"return action started timer")in
 let same=Soma_effect.export(A.prompt_program sleep (fun _->Lwt.return"")(P.Input_return promise))in
 if same!=promise then failwith"prompt return copied native promise";
 let io=Shell.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)()in
 let unsupported=P.External_piped(io,fun _->P.External_done 0)in
 let site=try ignore(Soma_effect.export(A.external_finished unsupported));raise(Harness_failure"finished accepted nonterminal action")with Assert_failure site->site in
 if site<>("lx/shell_runtime_adapter.ml",24,56)then failwith"terminal assertion location changed";
 Printf.printf"PASS: signed prompt duration bounds, direct settled-promise identity and original terminal assertion site.\n%!"
