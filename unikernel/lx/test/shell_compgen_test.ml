module O=Ocaml_shell_compgen_reference
module P=Shell_compgen
module A=Shell_compgen_adapter
open O
let checked=ref 0
let ensure name value=incr checked;if not value then failwith name
let error=function Harness_failure _ as e->raise e|e->Printexc.to_string e
let phase p=match Lwt.state p with Lwt.Return n->`Return n|Lwt.Fail e->`Fail(error e)|Lwt.Sleep->`Pending
let effects io write={A.dash=(fun arg->arg<>""&&O.String.get arg 0='-');environment=(fun()->O.List.map fst io.state.State.state_env);
 functions=(fun()->O.List.map fst io.state.State.state_funcs);shell=O.shell_builtins;builtins=O.builtins;append=O.(@);
 concat_map=O.List.concat_map;filter=O.List.filter;starts_with=O.starts_with;sort=O.List.sort_uniq compare;render=O.unlines;write}
let source_effects (raw : A.operations) : P.operations={
 P.dash=raw.dash;environment=raw.environment;functions=raw.functions;shell=raw.shell;builtins=raw.builtins;
 append=raw.append;concat_map=raw.concat_map;filter=raw.filter;starts_with=raw.starts_with;
 sort=raw.sort;render=raw.render;write=raw.write}
let generated raw args=P.run(source_effects raw)args
let capture engine args mode cancel mutation fault_at=
 O.events:=[];O.ordinal:=0;O.fault:=None;O.hook:=(fun _->());
 let io={state={State.state_env=["alpha","1";"beta","2";"same","3";"","4";"\255x","5"];state_funcs=["fun1",1;"same",2;"apple",3]}}in
 let once=ref false in
 O.hook:=(fun name->if not !once then(match mutation,name with
 |1,"map"->once:=true;io.state<-{State.state_env=["changed","6"];state_funcs=["other",7]}
 |2,"append"->once:=true;io.state<-{io.state with State.state_funcs=["later",8]}
 |3,"collect"->once:=true;io.state<-{io.state with State.state_env=["collect",9 |> string_of_int]}
 |4,"prefix"->once:=true;io.state<-{io.state with State.state_funcs=[]}
 |_ ->()));
 let gate,wake=Lwt.task()in
 let write text=O.emit "write"[text];match mode with
 |0->Lwt.return_unit|1->Lwt.fail(Fault 701)|2->raise(Fault 702)|_->gate in
 O.fault:=fault_at;
 let run ()=match engine with
  | `Original -> O.run io args{o=write}
  | `Frozen -> A.run(effects io write)args
  | `Generated -> generated(effects io write)args in
 let observed=Lwt.with_value O.scope(Some "caller")(fun()->try `Promise(run())with Harness_failure _ as e->raise e|e->`Throw(error e))in
 let initial=match observed with `Throw e->`Throw e|`Promise p->phase p in
 let initial_events=List.rev !(O.events)in
 (match observed with `Promise p->if cancel then Lwt.cancel p;if mode=3&&Lwt.is_sleeping gate then Lwt.with_value O.scope(Some "resolver")(fun()->Lwt.wakeup wake())|_->());
 let final=match observed with `Throw e->`Throw e|`Promise p->phase p in
 O.fault:=None;O.hook:=(fun _->());initial,final,initial_events,List.rev !(O.events),io.state
let check args mode cancel mutation fault_at=
 let old=capture `Original args mode cancel mutation fault_at in
 let frozen=capture `Frozen args mode cancel mutation fault_at in
 if old<>frozen then failwith "frozen compgen adapter differs from independent original";
 let fresh=capture `Generated args mode cancel mutation fault_at in
 incr checked;if old<>fresh then failwith(Printf.sprintf"compgen#%d args=%s mode=%d mutation=%d fault=%s" !checked(String.concat","args)mode mutation(Option.fold~none:"none"~some:string_of_int fault_at));old
let ()=
 let tokens=["-e";"-v";"-A";"variable";"export";"function";"builtin";"command";"keyword";"-b";"-c";"-k";"--";"-";"-x";"";"a";"same";"\255"]in
 let cases=ref[[]]in
 List.iter(fun a->cases:=[a]::!cases;List.iter(fun b->cases:=[a;b]::!cases;List.iter(fun c->cases:=[a;b;c]::!cases)tokens)tokens)tokens;
 List.iter(fun args->ignore(check args 0 false 0 None))!cases;
 let rng=Random.State.make[|1729;113|]in
 for _=1 to 10000 do
  let args=List.init(Random.State.int rng 12)(fun _->List.nth tokens(Random.State.int rng(List.length tokens)))in
  ignore(check args(Random.State.int rng 4)(Random.State.bool rng)(Random.State.int rng 5)None)
 done;
 List.iter(fun args->for mode=0 to 3 do for mutation=0 to 4 do
  let _,_,events,_,_=check args mode false mutation None in
  List.iteri(fun n _->ignore(check args mode false mutation(Some n)))events
 done done)[["-e"];["-b";"-e";"-A";"function";"a"];["-A";"keyword"];["-e";"-e"];[]];
 Printf.printf"PASS: %d compgen grammar/output/order/live-state/fault/scope/promise comparisons\n%!" !checked
let ()=
 let io=Shell.make_io~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["alpha","one";"beta","two"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
 let output=Buffer.create 16 in
 let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let result=Shell.command io["compgen";"-e";"al"]~stdin:Cmd.no_input out in
 ensure"actual production compgen branch"(Lwt.state result=Lwt.Return 0&&Buffer.contents output="alpha\n")
let raw_effects environment functions write={A.dash=(fun arg->arg<>""&&arg.[0]='-');environment;functions;shell=O.shell_builtins;builtins=O.builtins;
 append=List.append;concat_map=List.concat_map;filter=List.filter;starts_with=Cmd.starts_with;sort=List.sort_uniq compare;render=Cmd.unlines;write}
let ()=
 O.fault:=None;O.hook:=(fun _->());
 let measure label run=
  Gc.full_major();let bytes=Gc.allocated_bytes()and time=Sys.time()in let value=run()in
  let allocated=Gc.allocated_bytes()-.bytes in
  Printf.printf"Compgen %s: %.0f allocated bytes,%.6f CPU seconds\n%!"label allocated(Sys.time()-.time);value,allocated in
 let io={state={State.state_env=[];state_funcs=[]}}in let out={o=(fun _->raise(Harness_failure"unexpected long-token output"))}in
 List.iter(fun size->let long="-"^String.make size 'x'in
  let old,ob=measure(Printf.sprintf"native unknown%d"size)(fun()->O.run io[long]out)in O.events:=[];
  let fresh,nb=measure(Printf.sprintf"Source unknown%d"size)(fun()->generated(raw_effects(fun()->[])(fun()->[])out.o)[long])in
  ensure"long option changed result"(phase old=`Return 1&&phase fresh=`Return 1);
  ensure"long option allocation amplified"(nb<=ob+.8192.)
 )[1024*1024;64*1024*1024];
 let operand=Bytes.to_string(Bytes.of_string"prefix")in
 let _,prefix=P.parse(fun a->a<>""&&a.[0]='-')[]""[operand]in
 ensure"operand prefix string identity"(prefix==operand);
 let _,prefix=P.parse(fun _->assert false)[]""["--";operand;"ignored"]in
 ensure"delimiter prefix string identity"(prefix==operand);
 let flags=List.init 1000000(fun _->"-e")in
 let kinds,prefix=P.parse(fun _->false)[]""flags in
 ensure"million flags parse tail safety"(List.length kinds=1000000&&prefix="");
 let keys=List.init 1000000(fun _->"same")in
 let calls=ref 0 and output=ref""in
 let result=generated(raw_effects(fun()->incr calls;keys)(fun()->[])(fun text->output:=text;Lwt.return_unit))["-e"]in
 ensure"million kept names native list tail safety"(!calls=1&& !output="same\n"&&phase result=`Return 0)
let[@inline never] pending_marker original=
 O.fault:=None;O.hook:=(fun _->());O.events:=[];
 let marker=Bytes.make(1024*1024)'p'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let gate,wake=Lwt.task()in
 let write _=if Bytes.length(Sys.opaque_identity marker)<>1024*1024 then raise(Harness_failure"marker");gate in
 let io={state={State.state_env=["held","value"];state_funcs=[]}}in
 let promise=if original then O.run io["-e"]{o=write}else generated(raw_effects(fun()->["held"])(fun()->[])write)["-e"]in
 O.events:=[];weak,promise,wake
let ()=
 let old,op,ow=pending_marker true and fresh,np,nw=pending_marker false in
 Gc.full_major();Gc.full_major();
 ensure"terminal output mapper retained consumed provider"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
 Lwt.wakeup ow();Lwt.wakeup nw();ensure"provider pruning changed terminal result"(phase op=`Return 0&&phase np=`Return 0);
 (* Unrelated driver exceptions must never become compared native failures. *)
 let io={state={State.state_env=["a","b"];state_funcs=[]}}in
 let escaped=try ignore(generated(raw_effects(fun()->raise(Harness_failure"guard"))(fun()->[])(fun _->Lwt.return_unit))["-e"]);false with Harness_failure"guard"->true in
 ensure"harness guard did not escape"escaped;
 Printf.printf"PASS: %d final compgen checks including actual branch,long-token allocation,1M flags/kept names and Weak lifetimes\n%!" !checked

let ()=
 let marker=Fault 1010 in
 let text=Bytes.to_string(Bytes.of_string "borrowed completion output") in
 let exact_output mode engine=
  let pending,wake=Lwt.task() in
  let given=if mode=1 then Lwt.fail marker else pending in
  let calls=ref [] in
  let write value=
   ensure "completion output copied the original string" (value==text);
   calls:=Lwt.get O.scope::!calls;
   if mode=0 then raise marker else given in
  let effects=raw_effects (fun()->[]) (fun()->[]) write in
  let result=try Some(Lwt.with_value O.scope (Some "caller")
     (fun()->engine effects (P.Write text))) with exn when exn==marker->None in
  let inspect()=match result with
   | None->`Throw
   | Some p->match Lwt.state p with
    | Lwt.Sleep->`Pending
    | Lwt.Return status->`Return status
    | Lwt.Fail error when error==marker->`Exact_rejection
    | Lwt.Fail Lwt.Canceled->`Cancelled
    | Lwt.Fail error->raise error in
  let initial=inspect() in
  (match mode with 2->Lwt.wakeup wake()|3->Lwt.wakeup_exn wake marker|4->Option.iter Lwt.cancel result|_->());
  let aliases=Option.exists(fun p->Obj.repr p==Obj.repr given)result in
  initial,inspect(),aliases,!calls in
 let source effects action=P.run_action(source_effects effects)action in
 for mode=0 to 4 do
  ensure "completion terminal map changed raw provider phase or identity"
    (exact_output mode A.run_action=exact_output mode source)
 done;
 Printf.printf"PASS: completion output borrows text and preserves exact failure, raw map and cancellation phases (%d total)\n%!" !checked

let ()=
 let captured_names run=
  let selected=ref None in
  let borrowed=Bytes.to_string(Bytes.of_string "first") in
  let later=Bytes.to_string(Bytes.of_string "later") in
  let before=[borrowed] and after=[later] in
  let current=ref before in
  let base=raw_effects (fun()-> !current) (fun()->[]) (fun _->Lwt.return_unit) in
  let raw={base with A.concat_map=(fun project categories->
   selected:=Some project;
   match categories with [kind]->project kind|_->raise(Harness_failure"expected one category"));
   filter=(fun _ names->
    ensure "compgen copied collected native names" (names==before);
    names);
   sort=(fun names->
    ensure "compgen copied filtered native names" (names==before);
    names)} in
  ensure "captured compgen collection changed result" (phase(run raw ["-e"])=`Return 0);
  current:=after;
  let project=Option.get !selected in
  ensure "compgen callback lost live borrowed environment after return" (project P.Variables==after) in
 List.iter captured_names [A.run;generated];
 Printf.printf"PASS: escaped completion projection stays live and native list identities survive every stage (%d total)\n%!" !checked
