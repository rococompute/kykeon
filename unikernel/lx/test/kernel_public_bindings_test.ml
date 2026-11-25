module F=Kernel_public_bindings_frozen
module S=Kernel_public_bindings_production
let require label value=if not value then failwith label
module O=F.Build()
module N=S.Build()
let ()=
 require "callback synchronous/rejected fault phase"(O.fault_path()=N.fault_path());
 O.public_layouts();N.public_layouts();O.generic();N.generic();O.contexts();N.contexts();O.lifetime();N.lifetime();
 let module O2=F.Build()in let module N2=S.Build()in
 require "return closure sharing"((O.ret==O2.ret)=(N.ret==N2.ret));
 require "bind function sharing"((O.( let* )==O2.( let* ))=(N.( let* )==N2.( let* )));
 let old=O.allocation()and current=N.allocation()in require "exact generic return/bind allocation"(old=current);
 let a,b,c=old in Printf.printf "PASS: complete Kernel includes and generic bind/return preserve public signatures, nominal/mutable layouts, borrowed factory/bind function identities, generic values, exact promises/faults/context/cancellation, natural Weak lifetimes and allocation %.0f/%.0f/%.0f B.\n%!"a b c
