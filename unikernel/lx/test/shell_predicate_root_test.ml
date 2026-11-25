module F=Shell_predicate_root_frozen
module S=Shell_predicate_root_production
let require label value=if not value then failwith label
let initialize before fail=
 let events,failure,fault=if before then F.events,F.failure,F.fault else S.events,S.failure,S.fault in events:=[];failure:=fail;
 let result=try(if before then let module V=F.Build()in ignore V.test_eval else let module V=S.Build()in ignore V.test_eval);true
 with error->require "exact construction exception"(error==fault);false in
 failure:=None;result,List.rev !events
let ()=
 require "construction sensitivity"(initialize true None=(true,["expr-prepare"]));
 require "construction phases"(initialize true None=initialize false None);
 require "exact expression preparation failure prefix"(initialize true(Some "expr-prepare")=initialize false(Some "expr-prepare"))
module O=F.Build()
module N=S.Build()
let ()=
 let module O2=F.Build()in let module N2=S.Build()in
 require "public dispatcher closed sharing"((O.test_eval_with==O2.test_eval_with)=(N.test_eval_with==N2.test_eval_with));
 require "default public partial sharing"((O.test_eval==O2.test_eval)=(N.test_eval==N2.test_eval));
 require "expression public partial sharing"((O.expr_eval==O2.expr_eval)=(N.expr_eval==N2.expr_eval));
 O.partials();N.partials();
 List.iter(fun stage->let old=O.exact_fault stage and fresh=N.exact_fault stage in
  require "exact failure prefix"(old=fresh)
 )["arithmetic";"setter";"reader";"evaluate";"map-effects";"map-native"];
 List.iter(fun public->List.iter(fun dbl->List.iter(fun args->
  F.events:=[];S.events:=[];
  let old=O.call public dbl args and fresh=N.call public dbl args in
  require "predicate result and environment mutation"(old=fresh);
  require "exact ordered IO derivations and maps"(!F.events= !S.events)
 )[[];["x","x"];["-n","-n";"x","x"];["-z","-z";"",""];["1","1";"-eq","-eq";"1","1"];
   ["1+2","1+2";"-eq","-eq";"3","3"];["-v","-v";"x","x"];["-o","-o";"errexit","errexit"];
   ["Abc","Abc";"=~","=~";"(A)(.*)","(A)(.*)"];["bad","bad";"-eq","-eq";"number","number"];
   ["x","x";"=","=";"x","x"];["(","(";"1","1";"=","=";"1","1"; ")",")"]]
 )[false;true])[false;true];
 List.iter(fun args->require "actual expression provider"(O.expr_eval args=N.expr_eval args))
 [[];["1";"+";"2"];["length";"hello"];["abc";":";"\\(a\\)bc"];["1";"/";"0"];["(";"1";"+";"2";")";"*";"3"]];
 F.observations:=[];S.observations:=[];
 Lwt.with_value F.context(Some "caller")(fun()->ignore(O.call false true["x","x"]));
 Lwt.with_value S.context(Some "caller")(fun()->ignore(N.call false true["x","x"]));
 require "caller context sensitivity"(List.mem("evaluate",Some "caller") !F.observations);
 require "caller context preserved"(!F.observations= !S.observations);
 O.lifetime();N.lifetime();
 let a,b=O.allocation()and c,d=N.allocation()in
 require "exact public and mapped predicate allocation"(a=c&&b=d);
 Printf.printf "PASS: actual Shell predicate roots preserve construction, closed sharing, exact callbacks/maps/labels/partials, predicate and expression results/environment changes, ordered faults/context, natural Weak lifetimes and exact allocation %.0f/%.0f B.\n%!"a b
