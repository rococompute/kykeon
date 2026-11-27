module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require name value=if not value then failwith name
let[@inline never] allocated make=Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(make()))done;Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in Printf.printf "%s allocation %.0f/%.0f B\n%!"label a b;require label(a=b)
let regex()=match Regex.compile Regex.Bre "a"with Ok re->re|Error e->failwith e
let old_regex=regex()and new_regex=regex()
let parts=[Before.Lit "x"]
let old_program=Before.parse~ere:false "s/a/x/"
let new_program=After.parse~ere:false "s/a/x/"
let input=Before.split_input~sep:'\n'"a\nb\n"
let execute before=
 if before then Before.execute old_program~quiet:false~sep:'\n'~read_file:(fun _->None)~filename:"file"input
 else After.execute new_program~quiet:false~sep:'\n'~read_file:(fun _->None)~filename:"file"input
let ()=
 require"original visual and spec"(Before.visual==After.visual && Before.spec==After.spec && After.spec==fst Sed_native.command_services);
 require"upper-row subtype"((After.apply_case: [`U]->string->string)`U "a"="A");
 require"closed and subset rows"(After.apply_case `L "A"="a" && After.apply_case `N "a"="a");
 require"actual execution result"(execute true=execute false);
 let old=Before.parse~ere:false "1p"and fresh=After.parse~ere:false "1p"in
 require"shared nominal instruction layout"(List.length old=List.length fresh);
 allocation"visual"(fun()->Before.visual "a\n" 0)(fun()->After.visual "a\n" 0);
 allocation"parse"(fun()->Before.parse~ere:false "s/a/x/")(fun()->After.parse~ere:false "s/a/x/");
 allocation"parse partial"(fun()->Before.parse~ere:false)(fun()->After.parse~ere:false);
 allocation"flatten"(fun()->Before.flatten old_program)(fun()->After.flatten new_program);
 allocation"split input"(fun()->Before.split_input~sep:'\n'"a\nb\n")(fun()->After.split_input~sep:'\n'"a\nb\n");
 allocation"case upper"(fun()->Before.apply_case `U "ab")(fun()->After.apply_case `U "ab");
 allocation"case lower"(fun()->Before.apply_case `L "AB")(fun()->After.apply_case `L "AB");
 allocation"case normal"(fun()->Before.apply_case `N "ab")(fun()->After.apply_case `N "ab");
 allocation"case partial"(fun()->Before.apply_case `U)(fun()->After.apply_case `U);
 allocation"substitution"(fun()->Before.substitute old_regex parts~global:true~nth:0"aba")
  (fun()->After.substitute new_regex parts~global:true~nth:0"aba");
 allocation"execute"(fun()->execute true)(fun()->execute false);
 allocation"execute partial"(fun()->Before.execute old_program)(fun()->After.execute new_program);
 allocation"facade initialization"(fun()->let module M=Before_build.Make()in M.apply_case)
  (fun()->let module M=After_build.Make()in M.apply_case);
 print_endline"PASS: complete Sed API/types/upper rows, original header objects, live parse/execute and exact allocation."
