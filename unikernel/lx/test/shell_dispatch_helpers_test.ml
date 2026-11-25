module F=Shell_dispatch_helpers_frozen
module S=Shell_dispatch_helpers_production
let require label value=if not value then failwith label
module O=F.Build()
module N=S.Build()
let ()=
 require "root initialization quiet"(!F.events=[]&& !S.events=[]);
 O.generic();N.generic();O.lookup();N.lookup();
 let old_external=O.external_call()and current_external=N.external_call()in
 require "external oracle input/output sensitivity"(old_external=(Uint63.of_int 9,["out","out";"err","err"],1));
 require "actual external command output"(old_external=current_external);
 O.pending();N.pending();
 require "mid-projection original token list lifetime"(O.parse_lifetime()=N.parse_lifetime());
 O.lookup_lifetime();N.lookup_lifetime();O.partial_lifetime();N.partial_lifetime();
 require "builtin callback closed sharing"(O.callback_matrix()=N.callback_matrix());
 let module O2=F.Build()in let module N2=S.Build()in
 require "public parser closed sharing"((O.parse_tokens==O2.parse_tokens)=(N.parse_tokens==N2.parse_tokens));
 require "public lookup closure sharing"((O.lookup_effects==O2.lookup_effects)=(N.lookup_effects==N2.lookup_effects));
 require "public external closure sharing"((O.external_==O2.external_)=(N.external_==N2.external_));
 List.iter(fun stage->require("exact exception prefix "^stage)(O.fault_at stage=N.fault_at stage))["parse";"project";"lookup";"membership";"external"];
 let old_context=Lwt.with_value F.context(Some"context")O.context_call in
 let current_context=Lwt.with_value S.context(Some"context")N.context_call in
 require "context observation sensitivity"(old_context=["external",Some"context"]);
 require "same Lwt dynamic context"(old_context=current_context);
 let old=O.allocations()and current=N.allocations()in require "exact dispatch helper allocation"(old=current);
 let a,b,c=old in Printf.printf "PASS: Shell dispatch helpers retain generic parser slots, exact projection lifetime, live lookup state, borrowed owners/providers, labels/partials, closure sharing, exceptions, promises/context/cancellation and allocation %.0f/%.0f/%.0f B.\n%!"a b c
