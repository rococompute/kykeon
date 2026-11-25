module F=Shell_arithmetic_root_frozen
module S=Shell_arithmetic_root_production
let require label value=if not value then failwith label
let initialize before failure=
 let stages,fail=if before then F.stages,F.failure else S.stages,S.failure in stages:=[];fail:=failure;
 let ok=try(if before then let module V=F.Build()in ignore V.arithmetic_evaluator else let module V=S.Build()in ignore V.arithmetic_evaluator);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;ok,List.rev !stages
let ()=
 let old=initialize true None and current=initialize false None in
 require "original construction sensitivity"(snd old=["evaluator"]);require "construction phases"(old=current);
 require "construction fault and exact prefix"(initialize true(Some "evaluator")=initialize false(Some "evaluator"))
module O=F.Build()
module N=S.Build()
let protect f=try Ok(f())with Shell_io.Layout.Arith_error text->Error text
let matrix values=List.map(fun a->List.map((==)a)values)values
let token_identities before fn=
 let callbacks,budgets=if before then F.tokens_seen,F.budget_seen else S.tokens_seen,S.budget_seen in
 callbacks:=[];budgets:=[];ignore(fn "1+x");ignore(fn "1+x");
 matrix(List.concat !callbacks),matrix !budgets
let graph before=
 let evaluator=Weak.create 1 and arithmetic=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in
   Weak.set evaluator 0(Some V.arithmetic_evaluator);Weak.set arithmetic 0(Some V.arith);V.expected_arith:=Some V.arith;V.arith_io
  else let module V=S.Build()in
   Weak.set evaluator 0(Some V.arithmetic_evaluator);Weak.set arithmetic 0(Some V.arith);V.expected_arith:=Some V.arith;V.arith_io in
 let[@inline never] hold()=let io_arith=prepare()in
  Gc.full_major();Gc.full_major();
  require "I/O helper keeps the public arithmetic and evaluator functions"(Weak.check evaluator 0&&Weak.check arithmetic 0);
  ignore(Sys.opaque_identity(io_arith(O.make_io[])"1"))in
 hold();Gc.full_major();Gc.full_major();
 require "dropped I/O helper releases evaluator and public arithmetic"(not(Weak.check evaluator 0)&&not(Weak.check arithmetic 0))
let ()=
 F.numeric_seen:=[];S.numeric_seen:=[];
 O.generic();N.generic();O.partials();N.partials();O.getter_fault();N.getter_fault();
 require "lexical numeric primitive hooks remain active"(List.exists(fun(name,_,_)->name="format") !F.numeric_seen);
 require "borrowed numeric primitives retain exact calls"(!F.numeric_seen= !S.numeric_seen);
 let module O2=F.Build()in let module N2=S.Build()in
 require "token wrapper closed sharing"((O.arith_tokens==O2.arith_tokens)=(N.arith_tokens==N2.arith_tokens));
 require "public arithmetic closure sharing"((O.arith==O2.arith)=(N.arith==N2.arith));
 require "I/O arithmetic closure sharing"((O.arith_io==O2.arith_io)=(N.arith_io==N2.arith_io));
 require "parameter wrapper closed sharing"((O.parameter_value==O2.parameter_value)=(N.parameter_value==N2.parameter_value));
 graph true;graph false;
 List.iter(fun stage->
  let run before=
   let events,fail,exception_=if before then F.stages,F.failure,F.fault else S.stages,S.failure,S.fault in
   events:=[];fail:=Some stage;
   (try(if before then O.fault_call stage else N.fault_call stage);failwith "expected root leaf error"with caught->require "exact root leaf fault"(caught==exception_));
   fail:=None;List.rev !events in
  let old=run true and current=run false in require "leaf fault order sensitivity"(old=[stage]);require "exact root leaf fault prefix"(old=current)
 )["tokens";"arithmetic";"arithmetic-io";"parameter"];
 require "token constructor callback and budget literal sharing"(token_identities true O.arith_tokens=token_identities false N.arith_tokens);
 List.iter(fun text->require "token output/fault"(protect(fun()->O.arith_tokens text)=protect(fun()->N.arith_tokens text));require "arithmetic result and ordered effects"(O.evaluate text=N.evaluate text))
 ["";"1+2*3";"x+=2";"x++ + ++x";"alias+=3";"0 && (x=99,1/0)";"x/0";"1<<64";"2**3**2";"64#Z@_";"08";"${missing";string_of_int min_int;string_of_int max_int];
 require "I/O arithmetic"(O.io_probe()=N.io_probe());
 List.iter(fun spec->require "parameter results, ordered effects and mutation"(O.parameter_probe spec=N.parameter_probe spec))
 ["v";"empty:-fallback";"missing:=value";"#v";"v#A*";"v%.*";"v/a/Z";"1";"@";"v:1:3";"v^^"];
 F.observations:=[];S.observations:=[];O.promises();N.promises();
 require "caller Lwt context sensitivity"(List.mem("parameter",Some "expansion") !F.observations);
 require "caller Lwt context unchanged"(!F.observations= !S.observations);
 O.lifetime();N.lifetime();
 let old=O.allocations()and current=N.allocations()in require "exact arithmetic steady-state allocation"(old=current);
 let a,b,c=old in Printf.printf "PASS: complete Shell arithmetic assembly preserves generic setters/open rows, initialization, borrowed providers, callback/literal pools, labels/partials, actual arithmetic/expansion effects, promises/context/cancellation, lifetimes and exact allocation %.0f/%.0f/%.0f B.\n%!"a b c
