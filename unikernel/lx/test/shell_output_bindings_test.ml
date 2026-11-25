module F=Shell_output_bindings_frozen
module S=Shell_output_bindings_production
let require label value=if not value then failwith label
module O=F.Build()
module N=S.Build()
let ()=
 require "all provider aliases initialize quietly"(!F.events=[]&& !S.events=[]);
 O.identities();N.identities();O.generic();N.generic();O.partials();N.partials();
 let strings=["";"a";"x y\n";"a\000b\255";"é𐍈";"\\n\\t\\cignored";"'\"\\$*?[x]";"%s:%s";"%d %x %q";"%b"]in
 let arguments=[[];[""];["1";"two";"three"];["-ab";"-c";"--";"tail"];["a\n";"b\000"]]in
 List.iter(fun text->List.iter(fun args->require "actual provider result matrix"(O.evaluate text args=N.evaluate text args))arguments)strings;
 let random=Random.State.make[|812;63|]in
 for _=1 to 200 do let text=String.init(Random.State.int random 50)(fun _->Char.chr(Random.State.int random 256))in
  require "binary output/quoting result matrix"(O.evaluate text["x";"1"]=N.evaluate text["x";"1"])done;
 List.iter(fun stage->require("exact leaf fault prefix "^stage)(O.fault_at stage=N.fault_at stage))
  ["lines";"unlines";"opt_flags";"echo_escapes";"shell_quote";"backslash_quote";"printf_format"];
 require "exact generic membership exception"(O.membership_fault()=N.membership_fault());
 let old_context=Lwt.with_value F.context(Some"output")O.context_call in
 let current_context=Lwt.with_value S.context(Some"output")N.context_call in
 require "positive dynamic context sensitivity"(old_context=["shell_quote",Some"output";"has",Some"output"]);
 require "same dynamic context"(old_context=current_context)
let graph before index=
 let weak=ref(Weak.create 0)and observed=ref []in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in weak:=V.owners;V.keep index
  else let module V=S.Build()in weak:=V.owners;V.keep index in
 let[@inline never] hold()=let keeper=prepare()in Gc.full_major();Gc.full_major();
  observed:=List.init 8(fun i->Weak.check !weak i);ignore(Sys.opaque_identity keeper)in
 hold();Gc.full_major();Gc.full_major();
 require "all dropped helper owners released"(List.init 8(fun i->Weak.check !weak i)=List.init 8(fun _->false));!observed
let ()=
 for i=0 to 7 do let old=graph true i and current=graph false i in
  require "keeper retains its original provider owner"(List.nth old i);
  require "same independent borrowed owner graph"(old=current)done;
 let module O2=F.Build()in let module N2=S.Build()in
 require "generic membership closure sharing"((O.has==O2.has)=(N.has==N2.has));
 let old=O.allocations()and current=N.allocations()in require "exact all-eight-helper allocation"(old=current);
 Printf.printf "PASS: eight Shell output bindings preserve actual function identities, generic membership, binary/quote/format results, quiet partials, exact faults/context, all eight natural Weak owner graphs and native/bytecode allocation %s B.\n%!"(String.concat "/"(List.map(Printf.sprintf "%.0f")old))
