module F=Shell_entry_root_frozen
module S=Shell_entry_root_production
let require label value=if not value then failwith label
let initialize before fail=
 let events,failure,fault=if before then F.events,F.failure,F.fault else S.events,S.failure,S.fault in events:=[];failure:=fail;
 let value=try(if before then let module V=F.Build()in V.clear()else let module V=S.Build()in V.clear());true
 with error->require "exact binding initialization fault"(error==fault);false in failure:=None;value,List.rev !events
let ()=
 require "binding construction sensitivity"(initialize true None=(true,["bind"]));
 require "binding construction phase"(initialize true None=initialize false None);
 require "binding failure phase"(initialize true(Some "bind")=initialize false(Some "bind"))
module O=F.Build()
module N=S.Build()
let matrix xs=List.map(fun a->List.map((==)a)xs)xs
let graph before=
 let top=Weak.create 1 and exit=Weak.create 1 and command=Weak.create 1 in
 let[@inline never] prepare()=if before then let module V=F.Build()in
  Weak.set top 0(Some V.runtime_top_native);Weak.set exit 0(Some V.script_exit);Weak.set command 0(Some V.command);V.clear();V.run
 else let module V=S.Build()in
  Weak.set top 0(Some V.runtime_top_native);Weak.set exit 0(Some V.script_exit);Weak.set command 0(Some V.command);V.clear();V.run in
 let[@inline never] hold()=let run=prepare()in Gc.full_major();Gc.full_major();
  require "public runner retains original top/exit/command providers"(Weak.check top 0&&Weak.check exit 0&&Weak.check command 0);ignore(Sys.opaque_identity run)in
 hold();Gc.full_major();Gc.full_major();require "dropped runner releases its providers"(not(Weak.check top 0)&&not(Weak.check exit 0)&&not(Weak.check command 0))
let ()=
 let module O2=F.Build()in let module N2=S.Build()in
 require "script body sharing"((O.script_body==O2.script_body)=(N.script_body==N2.script_body));
 require "public runner sharing"((O.run==O2.run)=(N.run==N2.run));O.partials();N.partials();
 List.iter(fun stage->require "exact script/top failure prefix"(O.fault_at stage=N.fault_at stage))["complete";"lex";"parse";"entry";"parsed";"command.raw";"run"];
 require "original assertion source location sensitivity"(O.assertion()=Some("lx/shell.ml",28204,86));require "exact invalid prepared assertion location"(O.assertion()=N.assertion());
 List.iter(fun text->F.events:=[];S.events:=[];require "actual script result/output/environment"(O.call_script text=N.call_script text);require "actual script callback order"(!F.events= !S.events))
 ["";"true";"false";"printf hi";"x=8; printf '%s' \"$x\"";"if true; then printf yes; fi";"printf hi | cat";"for x in a b; do printf %s \"$x\"; done";"if";"(";"echo one; sh -c 'printf two'"];
 List.iter(fun args->require "actual public run IO/environment"(O.call_public args=N.call_public args))[["true"];["false"];["printf";"hello"];["sh";"-c";"printf hello"];["unknown-script-command"]];
 let a,b,c=O.identities()and d,e,f=N.identities()in require "handler/assertion/diagnostic/PWD alias matrices"(matrix a=matrix d&&matrix b=matrix e&&matrix c=matrix f);
 F.observations:=[];S.observations:=[];O.promise();N.promise();require "caller context observed"(List.mem("run",Some "run") !F.observations);require "same caller contexts"(!F.observations= !S.observations);
 graph true;graph false;
 let a,b=O.allocation()and c,d=N.allocation()in require "exact script body/public runner allocation"(a=c&&b=d);
 Printf.printf "PASS: actual Shell script entry roots preserve native phases, same mutual group/providers, labels/partials, nested callbacks/literals/assertions, real script/top IO/state/faults, exact promises/context/cancellation, Weak graph and allocation %.0f/%.0f B.\n%!"a b
