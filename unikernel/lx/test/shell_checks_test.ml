open Lwt.Infix
module P=Shell_checks
module A=Shell_checks_adapter
module O=Ocaml_shell_checks_reference
open O
let checked=ref 0 and comparisons=ref 0
let ensure name condition=incr checked;if not condition then failwith name
let error=function Harness_failure _ as exn->raise exn|exn->Printexc.to_string exn
let phase promise=match Lwt.state promise with Lwt.Return n->`Return n|Lwt.Fail exn->`Fail(error exn)|Lwt.Sleep->`Pending
let operations output={A.reverse=O.List.rev;pairs=O.List.map;test=(fun dbl args->O.test_eval()~dbl args);expression=O.expr_eval;
 join=O.String.concat;arithmetic=O.arith_io();fold=O.List.fold_left;arithmetic_error=(function Arith_error text->Some text|_->None);
 output;stdout=(fun (output:Shell.out)text->output.o text);stderr=(fun (output:Shell.out)text->output.e text)}
type case={operation:P.operation;name:string;args:string list;answer:int;values:int list;expression:string;mode:int;cancel:bool;mutation:int;writer_arith:bool}
let base={operation=P.Check_test;name="test";args=["value"];answer=0;values=[1;0;-1];expression="0";mode=0;cancel=false;mutation=0;writer_arith=false}
let capture ?fault_at ?(injected=Fault 77) original c=
 O.events:=[];O.ordinal:=0;O.failure:=None;O.injected:=injected;O.hook:=(fun _->());O.borrowed_args:=None;O.last_pairs:=None;
 let args=Stdlib.List.map(fun value->Bytes.to_string(Bytes.of_string value))c.args and name=Bytes.to_string(Bytes.of_string c.name)in
 let message=Bytes.to_string(Bytes.of_string"checked error")and value=Bytes.to_string(Bytes.of_string c.expression)in
 O.boolean:=(if c.answer=0 then Ok true else if c.answer=1 then Ok false else Error message);
 O.expression:=(if c.answer=2 then Error message else Ok value);O.arithmetic_values:=c.values;
 let state=ref[]and once=ref false and outputs=ref[]and queue=Queue.create()and raw=ref[]in
 let mutate event=if not !once then match c.mutation,event with
 |1,"reverse"->once:=true;(match Stdlib.List.rev args with last::_ when String.length last>0->Bytes.set(Bytes.unsafe_of_string last)0 'x'|_->())
 |2,"pairs"->once:=true;(match args with first::_ when String.length first>0->Bytes.set(Bytes.unsafe_of_string first)0 'y'|_->())
 |3,"test-single"|3,"test-double"->once:=true;if String.length name>0 then Bytes.set(Bytes.unsafe_of_string name)0 'z'
 |4,"join"->once:=true;Stdlib.List.iter(fun value->if String.length value>0 then Bytes.set(Bytes.unsafe_of_string value)0 'Q')args
 |5,"fold"->once:=true;Stdlib.List.iter(fun value->if String.length value>0 then Bytes.set(Bytes.unsafe_of_string value)0 'R')args
 |6,"arithmetic"->once:=true;Stdlib.List.iter(fun value->if String.length value>0 then Bytes.set(Bytes.unsafe_of_string value)0 'S')args
 |_ ->()in
 O.hook:=mutate;
 O.test_hook:=(fun _ pairs->state:=("test:"^string_of_int(Stdlib.List.length pairs))::!state);
 O.arithmetic_hook:=(fun text->state:=("arithmetic:"^text)::!state;
  if text="arith"||String.starts_with~prefix:"arith "text then raise(Arith_error message);
  if text="foreign"then raise(Fault 991));
 let write is_error text=
  O.record(if is_error then "stderr"else"stdout")[text];outputs:=(is_error,Bytes.to_string(Bytes.of_string text))::!outputs;
  if c.writer_arith then raise(Arith_error"writer arithmetic error");
  let finish()=if c.mutation=7&&String.length value>0 then Bytes.set(Bytes.unsafe_of_string value)0 '1';
   if c.mutation=8&&String.length message>0 then Bytes.set(Bytes.unsafe_of_string message)0 'X'in
  match c.mode with
  |1->Lwt.fail(Fault 701)|2->raise(Fault 702)
  |3|4|5->let promise,wake=Lwt.task()in raw:=promise::!raw;
   if c.mode<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then begin finish();if c.mode=3 then Lwt.wakeup wake()else Lwt.wakeup_exn wake(Fault 703)end)queue;promise
  |_->finish();Lwt.return_unit in
 let output={Shell.o=write false;e=write true}in O.failure:=fault_at;
 let start()=if original then O.run()c.operation name args output else A.run(operations output)c.operation name args in
 let observed=Lwt.with_value O.context(Some"caller")(fun()->try `Promise(start())with Harness_failure _ as exn->raise exn|exn->`Throw(error exn))in
 let get()=match observed with `Throw text->`Throw text|`Promise promise->phase promise in
 let states=ref[get()]and before=Stdlib.List.rev !(O.events)in
 (match observed with `Promise promise when c.cancel->Lwt.cancel promise|_->());
 while not(Queue.is_empty queue)do let wake=Queue.take queue in Lwt.with_value O.context(Some"resolver")wake;states:=get()::!states done;
 states:=get()::!states;
 let input_alias=Option.map(fun values->values==args)!(O.borrowed_args)in
 let pair_alias=Option.map(Stdlib.List.for_all(fun(a,b)->a==b))!(O.last_pairs)in
 let raw_states=Stdlib.List.map(fun promise->match Lwt.state promise with Lwt.Return()->"return"|Lwt.Fail exn->error exn|Lwt.Sleep->"pending")!raw in
 O.failure:=None;O.hook:=(fun _->());O.test_hook:=(fun _ _->());O.arithmetic_hook:=(fun _->());
 Stdlib.List.rev !states,before,Stdlib.List.rev !(O.events),Stdlib.List.rev !outputs,Stdlib.List.rev !state,args,name,value,message,input_alias,pair_alias,raw_states
let compare_case ?fault_at ?injected c=
 let old=capture ?fault_at ?injected true c and fresh=capture ?fault_at ?injected false c in
 incr checked;incr comparisons;if old<>fresh then begin
  let show(states,_,events,_,_,_,_,_,_,_,_,_)=Format.asprintf"%s\n%s"(Marshal.to_string states[]|>String.escaped)(String.concat"\n"(Stdlib.List.map(fun(n,t,s)->n^":"^String.concat"|"t^"@"^Option.value s~default:"none")events))in
  failwith(Printf.sprintf"checks mismatch#%d name%S args=%s answer%d mode%d mutation%d fault%s\nOLD%s\nNEW%s" !checked c.name(String.concat"|"c.args)c.answer c.mode c.mutation(Option.fold~none:"none"~some:string_of_int fault_at)(show old)(show fresh))end;old
let operations_and_names=[P.Check_test,"test";P.Check_test,"[";P.Check_double,"[[";P.Check_arithmetic,"((";P.Check_let,"let";P.Check_expr,"expr"]
let fixtures=[[];[""];["x"];["x";"]"];["x";"]]"];["]"];["]]"];["a";"b"];["arith"];["foreign"];["1";"+";"2"];["bad";"0"]]
let ()=
 Stdlib.List.iter(fun(operation,name)->Stdlib.List.iter(fun args->for answer=0 to 2 do for mode=0 to 5 do for mutation=0 to 8 do
  ignore(compare_case{base with operation;name;args;answer;mode;mutation;cancel=mode=5})done done done)fixtures)operations_and_names;
 Stdlib.List.iter(fun(operation,name)->Stdlib.List.iter(fun args->Stdlib.List.iter(fun mode->
  let c={base with operation;name;args;answer=2;mode;cancel=mode=5}in let _,_,events,_,_,_,_,_,_,_,_,_=compare_case c in
  Stdlib.List.iteri(fun i _->Stdlib.List.iter(fun injected->ignore(compare_case~fault_at:i~injected c))[Fault 88;Arith_error"injected arithmetic error";Vfs.Err 5])events
 )[0;3;5])[["x";"]"];["arith"];["1";"2"]])operations_and_names;
 let rng=Random.State.make[|0x43484543;1729|]and tokens=["";"x";"0";"1";"-1";"arith";"foreign";"]";"]]";"=";"+";"\000\255"]in
 for _=1 to 5000 do let operation,name=Stdlib.List.nth operations_and_names(Random.State.int rng 6)in
  let args=Stdlib.List.init(Random.State.int rng 12)(fun _->Stdlib.List.nth tokens(Random.State.int rng(Stdlib.List.length tokens)))in
  let mode=Random.State.int rng 6 in ignore(compare_case{base with operation;name;args;answer=Random.State.int rng 3;mode;cancel=mode=5;mutation=Random.State.int rng 9;expression=(if Random.State.bool rng then"0"else"value");values=[min_int;0;max_int]})
 done;
 Printf.printf"PASS: %d test/bracket/arithmetic/let/expr ordered-fault/alias/scope/promise differential observations\n%!" !comparisons
let last values=Stdlib.List.hd(Stdlib.List.rev values)
let ()=
 let answer c=let states,_,_,_,_,_,_,_,_,_,_,_=compare_case c in last states in
 ensure"single arithmetic Arith_error emitted diagnostics"(answer{base with operation=P.Check_arithmetic;name="((";args=["arith"]}=`Return 1);
 let c={base with operation=P.Check_arithmetic;name="((";args=["1"]}in
 let states,_,_,out,_,_,_,_,_,_,_,_=compare_case~fault_at:0~injected:(Arith_error"join")c in
 ensure"arithmetic join fault escaped original protected scope"(last states=`Return 1&&out=[]);
 ensure"let output-handler Arith_error was swallowed by fold catch"(match answer{base with operation=P.Check_let;name="let";args=["arith"];writer_arith=true}with `Throw _->true|_->false);
 ensure"test evaluator Arith_error was silently caught"(let states,_,_,_,_,_,_,_,_,_,_,_=compare_case~fault_at:1~injected:(Arith_error"pairs"){base with args=["x"]}in match last states with `Throw _->true|_->false);
 let states,_,_,_,_,_,_,_,_,_,_,_=compare_case{base with operation=P.Check_expr;name="expr";mode=3;mutation=7}in
 ensure"expr status read its value before pending output completed"(Stdlib.List.hd states=`Pending&&last states=`Return 0);
 let states,_,_,_,_,_,_,_,_,_,_,_=compare_case{base with answer=2;mode=5}in
 ensure"explicit pending diagnostic was misclassified"(Stdlib.List.for_all((=)`Pending)states);
 let probe c position=
  let escaped=try ignore(capture~fault_at:position~injected:(Harness_failure"driver-guard")false c);false with Harness_failure"driver-guard"->true in ensure"driver exception became a compared native result"escaped in
 probe base 0;probe{base with operation=P.Check_let;name="let";args=["arith"]}0;
 Printf.printf"PASS: numeric catch boundaries, deferred expr status, explicit pending and strict driver contracts (%d total)\n%!" !checked
let actual_io ()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["X","2"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let actual_run original io operation name args out=if original then O.actual_run io operation name args out else Shell.command io(name::args)~stdin:Cmd.no_input out
let ()=
 let fixtures=[P.Check_test,"test",[];P.Check_test,"test",["x"];P.Check_test,"test",["1";"-eq";"not-number"];
  P.Check_test,"[",["x";"]"];P.Check_test,"[",["x"];P.Check_double,"[[",["x"];
  P.Check_double,"[[",["value";"=~";"v.*";"]]"];
  P.Check_arithmetic,"((",[];P.Check_arithmetic,"((",["0"];P.Check_arithmetic,"((",["X+=3"];P.Check_arithmetic,"((",["bad";"+"];
  P.Check_let,"let",[];P.Check_let,"let",["0";"1"];P.Check_let,"let",["1";"0"];P.Check_let,"let",["X+=1";"1/0";"X+=10"];
  P.Check_expr,"expr",["0"];P.Check_expr,"expr",["1";"+";"2"];P.Check_expr,"expr",[]]in
 Stdlib.List.iter(fun(operation,name,args)->
  let run original=let io=actual_io()and output=ref[]in let write flag text=output:=(flag,text)::!output;Lwt.return_unit in
   let observed=try `Promise(actual_run original io operation name args{Shell.o=write false;e=write true})with exn->`Throw(error exn)in
   let state=match observed with `Promise p->phase p|`Throw text->`Throw text in state,Stdlib.List.rev !output,io.Shell.state.Shell_state.state_env in
  ensure"actual checked wrapper/public evaluator mutation differed"(run true=run false)
 )fixtures;
 Printf.printf"PASS: actual Shell.command wrappers use unchanged checked test/arith/expr helpers and preserve environment side effects (%d total)\n%!" !checked
let copy text=Bytes.to_string(Bytes.of_string text)
let ()=
 let literal original=
  let io=actual_io()and seen=ref[]in let write text=seen:=text::!seen;Lwt.return_unit in
  let out={Shell.o=write;e=write}in
  ignore(actual_run original io P.Check_let "let" []out);
  ignore(actual_run original io P.Check_let "let" []out);
  match !seen with second::first::_->
   ensure"empty let diagnostic lost canonical literal identity"(first==second);
   let saved=copy first in Bytes.set(Bytes.unsafe_of_string first)0 'X';
   ignore(actual_run original io P.Check_let "let" []out);
   let third=Stdlib.List.hd !seen in
   ensure"empty let literal mutation did not persist"(third==first&&third.[0]='X');
   Bytes.blit_string saved 0(Bytes.unsafe_of_string first)0(String.length saved)
  |_->raise(Harness_failure"missing empty-let diagnostic")in
 literal true;literal false;
 Stdlib.List.iter(fun original->Stdlib.List.iter(fun(operation,name,args)->
  let io=actual_io()and seen=ref[]in let write text=seen:=text::!seen;Lwt.return_unit in
  let out={Shell.o=write;e=write}in
  ignore(actual_run original io operation name args out);ignore(actual_run original io operation name args out);
  match !seen with second::first::_->ensure"dynamic wrapper output was incorrectly interned"(first<>""&&first=second&&first!=second)
  |_->raise(Harness_failure("missing dynamic wrapper diagnostic: "^name^":"^String.concat "|" args)))
  [P.Check_test,"[",["x"];P.Check_test,"test",["1";"-eq";"bad"];P.Check_double,"[[",["x";"bad";"y"];
   P.Check_let,"let",["1/0"];P.Check_expr,"expr",[];P.Check_expr,"expr",["x"]]) [true;false];
 Printf.printf"PASS: canonical empty-let pointer/mutation and fresh dynamic output contracts (%d total)\n%!" !checked

(* No capability facade: each weak slot points to the actual public record,
   argv spine or provider passed to Shell.command/the frozen raw body. *)
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let collect()=Gc.full_major();Gc.full_major()
let retention original operation name args cancel=
 let setup()=
  let payload=copy(String.make 1048576 'P')in
  let io=Shell.make_io~read:(fun _ _->Lwt.return payload)~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let provider_payload=copy(String.make 1048576 'I')in
  let stdin()=Lwt.return provider_payload in
  let pending,wake=Lwt.task()in
  let unused_payload=copy(String.make 1048576 'U')in
  let unused text=if text=unused_payload then raise(Harness_failure"unused output invoked")else Lwt.return_unit in
  let write _=pending in
  let out=if operation=P.Check_expr&&args<>[]then{Shell.o=write;e=unused}else{Shell.o=unused;e=write}in
  let args=Stdlib.List.map copy args in
  let watches=[weak(Obj.repr io);weak(Obj.repr out);weak(Obj.repr stdin);weak(Obj.repr unused_payload);weak(Obj.repr payload);weak(Obj.repr provider_payload)]@(if args=[]then[]else[weak(Obj.repr args)])in
  let promise=if original then O.actual_run io operation name args out else Shell.command io(name::args)~stdin out in
  promise,pending,wake,watches in
 let promise,pending,wake,watches=setup()in
 ensure"retention probe did not reach pending output"(phase promise=`Pending);
 collect();let before=Stdlib.List.map(fun slot->Weak.check slot 0)watches in
 ensure"terminal wrapper retained a consumed public capability/argv"(Stdlib.List.for_all not before);
 if cancel then Lwt.cancel promise else Lwt.wakeup wake();
 ensure"retention probe did not settle"(phase promise<>`Pending);
 ensure"output cancellation did not propagate"(not cancel||match Lwt.state pending with Lwt.Fail Lwt.Canceled->true|_->false);
 collect();ensure"settled wrapper retained a public capability"(Stdlib.List.for_all(fun slot->not(Weak.check slot 0))watches);
 before
let ()=
 Stdlib.List.iter(fun(operation,name,args)->Stdlib.List.iter(fun cancel->
  ensure"raw/public terminal retention differed"(retention true operation name args cancel=retention false operation name args cancel)) [false;true])
 [P.Check_let,"let",[];P.Check_test,"[",["x"];P.Check_expr,"expr",[];P.Check_expr,"expr",["value"]];
 Printf.printf"PASS: actual raw/public IO/output/argv/provider lifetime, settle and cancellation contracts (%d total)\n%!" !checked

let ()=
 (* List.map is the original OCaml generic TMC primitive; no recursive Source
    cursor or artificial budget replaces it. Pair identity and borrowed input
    are observable at the checked-evaluator boundary. *)
 let args=Stdlib.List.init 200001(fun index->if index=200000 then "]]"else "x")in
 Stdlib.List.iter(fun(operation,name)->ignore(compare_case{base with operation;name;args}))
  [P.Check_test,"test";P.Check_double,"[[";P.Check_test,"["];
 ignore(compare_case{base with operation=P.Check_let;name="let";args=Stdlib.List.init 200001(fun _->"1")});
 ignore(compare_case{base with operation=P.Check_arithmetic;name="((";args=Stdlib.List.init 200001(fun _->"1")});
 Printf.printf"PASS: 200001-element generic map/reverse/fold/join wrappers and shared pair strings (%d total, %d comparisons)\n%!" !checked !comparisons
let ()=
 Stdlib.List.iter(fun original->
  let setup()=
   let value=copy"0"in let args=[value]and io=actual_io()and pending,wake=Lwt.task()and line=ref None in
   let write text=line:=Some(weak text);pending in let out={Shell.o=write;e=(fun _->raise(Harness_failure"unexpected expr error"))}in
   let promise=actual_run original io P.Check_expr"expr"args out in
   promise,wake,weak value,weak args,Option.get !line in
  let promise,wake,value,args,line=setup()in collect();
  ensure"expr failed to retain only its result value until output completes"(Weak.check value 0&&not(Weak.check args 0)&&not(Weak.check line 0));
  (let mutate()=match Weak.get value 0 with Some text->Bytes.set(Bytes.unsafe_of_string text)0 '1'|None->raise(Harness_failure"lost pending expr value")in mutate());
  Lwt.wakeup wake();ensure"actual expr status ignored post-write alias mutation"(phase promise=`Return 0);
  collect();ensure"completed expr retained result value"(not(Weak.check value 0))
 )[true;false];
 Stdlib.List.iter(fun(operation,name,args,expected)->
  let _,_,_,_,_,_,_,_,_,borrowed,pairs,_=compare_case{base with operation;name;args}in
  ensure"native list boundary changed original input spine identity"(borrowed=Some expected);
  ensure"native pair construction copied borrowed strings"(pairs=Some true))
  [P.Check_test,"test",["x"],true;P.Check_double,"[[",["x"],true;
   P.Check_double,"[[",["x";"]]"],false;P.Check_test,"[",["x";"]"],false];
 Printf.printf"PASS: actual pending expr value-only retention and explicit list/pair identity (%d total, %d comparisons)\n%!" !checked !comparisons
let ()=
 Stdlib.List.iter(fun original->
  O.failure:=None;O.events:=[];O.hook:=(fun _->());O.boolean:=Ok true;
  let shared=copy"x"in let args=[shared;shared]and seen=ref false in
  O.test_hook:=(fun _ pairs->match pairs with [(a,b);(c,d)]->
   seen:=a==b&&a==c&&c==d&&a==shared;
   Bytes.set(Bytes.unsafe_of_string a)0 'y';ensure"shared borrowed argument alias split during pairing"(d="y")
   |_->raise(Harness_failure"shared pair fixture lost arity"));
  let out={Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  let promise=if original then O.run()P.Check_double"[["args out else A.run(operations out)P.Check_double"[["args in
  ensure"shared argument checked evaluator did not complete"(phase promise=`Return 0&& !seen);
  O.test_hook:=(fun _ _->());O.borrowed_args:=None;O.last_pairs:=None
 )[true;false];
 Printf.printf"PASS: shared argument string/pair alias mutation (%d total, %d comparisons)\n%!" !checked !comparisons
