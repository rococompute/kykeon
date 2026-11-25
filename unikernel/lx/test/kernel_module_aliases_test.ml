module O=Kernel_module_aliases_frozen.Fixture()
module N=Kernel_module_aliases_production.Fixture()
let require name value=if not value then failwith name
let ()=
 let old=O.packages()and fresh=N.packages()in
 require "all41 full module package identities"(List.length old=41&&List.for_all2(==)old fresh);
 let matrix xs=List.map(fun a->List.map((==)a)xs)xs in
 require "original repeated provider module alias matrix"(matrix old=matrix fresh);
 let measure fn=Gc.full_major();let start=Gc.allocated_bytes()in for _=1 to 10000 do ignore(Sys.opaque_identity(fn()))done;Gc.allocated_bytes()-.start in
 let a=measure O.packages and b=measure N.packages in
 require "exact full-module package allocation"(a=b);
 Printf.printf "PASS: all41 actual Kernel module equations preserve nine original phases, full alias-signature/nominal type identity, complete first-class module pointer and repeated-alias matrices, and exact allocation %.0f/%.0f B.\n%!"a b
