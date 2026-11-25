module O=Public_storage_types_frozen.Fixture()
module N=Public_storage_types_production.Fixture()
let require name value=if not value then failwith name
let collect()=Gc.full_major();Gc.full_major()
let measure fn=collect();let before=Gc.allocated_bytes()in for _=1 to 10000 do ignore(Sys.opaque_identity(fn()))done;Gc.allocated_bytes()-.before
let old_create()=let module M=Public_storage_types_frozen.Fixture()in M.make
let current_create()=let module M=Public_storage_types_production.Fixture()in M.make
let ()=
 O.probe();N.probe();O.field_lifetime();N.field_lifetime();
 let a=measure O.make and b=measure N.make in require "exact native constructor allocation"(a=b);
 let c=measure old_create and d=measure current_create in require "type witnesses add no initialization allocation"(c=d);
 Printf.printf "PASS: actual Shell data/kind/node and Kernel image exports preserve original/owned nominal equations, every constructor/inline record, mutable scalar/data/image fields, borrowed buffers/recursive tables/children/spans/segments, natural Weak owners and exact constructor/init allocation %.0f/%.0f B.\n%!"a c
