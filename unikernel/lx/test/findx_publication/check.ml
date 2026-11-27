module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require name value=if not value then failwith name
let[@inline never] allocated make=Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(make()))done;Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in Printf.printf "%s allocation %.0f/%.0f B\n%!"label a b;require label(a=b)
let old parse arg=try `Value(parse arg)with Before.Bad message->`Bad message|e->`Throw(Printexc.exn_slot_name e,Printexc.to_string e)
let fresh parse arg=try `Value(parse arg)with After.Bad message->`Bad message|e->`Throw(Printexc.exn_slot_name e,Printexc.to_string e)
let ()=
 require "original header and tail objects"(Before.replace_all==After.replace_all&&Before.kind_char==After.kind_char&&
 Before.perm_string==After.perm_string&&Before.months==After.months&&Before.tm_of==After.tm_of&&Before.ls_time==After.ls_time&&
 Before.parse_size_units==After.parse_size_units&&Before.parse_number==After.parse_number&&Before.parse_perm==After.parse_perm&&
 Before.printf_directive==After.printf_directive&&Before.cmp_ok==After.cmp_ok&&Before.xargs_spec==After.xargs_spec&&
 Before.split_quoted==After.split_quoted&&Before.delim_of==After.delim_of&&Before.xargs==After.xargs);
 List.iter(fun argument->
 require "size parser"(old Before.size_units argument=fresh After.size_units argument);
 require "number parser"(old Before.num_cmp argument=fresh After.num_cmp argument))
 ["";"0";"+7";"-12";"0c";"3k";"1M";"7T";"bad";"9223372036854775807";"\000q"];
 allocation "size"(fun()->Before.size_units "1M")(fun()->After.size_units "1M");
 allocation "number"(fun()->Before.num_cmp "+7")(fun()->After.num_cmp "+7");
 allocation "size failure"(fun()->old Before.size_units "bad")(fun()->fresh After.size_units "bad");
 allocation "number failure"(fun()->old Before.num_cmp "bad")(fun()->fresh After.num_cmp "bad");
 allocation "find partial"(fun()->Before.find)(fun()->After.find);
 allocation "full facade initialization"(fun()->let module M=Before_build.Make()in M.find)
  (fun()->let module M=After_build.Make()in M.find);
 print_endline "PASS: complete Findx public API, original header/tail objects, success/failure parser slots and exact allocations."
