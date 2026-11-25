module F=Shell_header_frozen
module S=Shell_header_production
let require label value=if not value then failwith label
module O=F.Build()
module N=S.Build()
let matrix values=List.map(fun a->List.map((==)a)values)values
let ()=
 O.public_types();N.public_types();O.exceptions();N.exceptions();O.partials();N.partials();O.lifetime();N.lifetime();
 let module O2=F.Build()in let module N2=S.Build()in
 require "all public module package identity matrices"(matrix(O.packages()@O2.packages())=matrix(N.packages()@N2.packages()));
 require "same borrowed public factory sharing"((O.make_io==O2.make_io)=(N.make_io==N2.make_io));
 let old=O.allocation()and current=N.allocation()in require "exact public IO factory allocation"(old=current);
 Printf.printf "PASS: complete Shell header retains five full module aliases, nominal token/command/chain/spawn types, all included records/fields and seven exception identities, actual optional-labelled factory, quiet partials, borrowed callbacks, natural Weak owners and allocation %.0f B.\n%!"old
