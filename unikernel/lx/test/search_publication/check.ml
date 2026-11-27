module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require label ok=if not ok then failwith label
let[@inline never] allocated f=Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in Printf.printf "%s allocation %.0f/%.0f B\n%!"label a b;require label(a=b)
let build make=match make~syntax:Regex.Ere~fixed:false~icase:false~word:false~line:false~smart:false["(a+)"]with Ok m->m|Error e->failwith e
let old_match=build Before.build and new_match=build After.build
let ()=
 require "all original public functions, tables and providers"(
 Before.grep_spec==After.grep_spec&&Before.rg_spec==After.rg_spec&&Before.rg_types==After.rg_types&&
 Before.parse_ignore==After.parse_ignore&&Before.ignore_verdict==After.ignore_verdict&&
 Before.build==After.build&&Before.word_ok==After.word_ok&&Before.spans==After.spans&&
 Before.expand_replacement==After.expand_replacement&&Before.replace_line==After.replace_line&&
 Before.primitives==After.primitives&&Before.native==After.native&&Before.search_text_with==After.search_text_with&&
 Before.search_text==After.search_text&&Before.search_file_with==After.search_file_with&&Before.search_file==After.search_file&&
 Before.grep_with==After.grep_with&&Before.rg_with==After.rg_with&&Before.grep==After.grep&&Before.rg==After.rg);
 let test _=false and groups _=[]in
 let original:Before.matcher={test;groups}in let fresh:After.matcher=original in
 require "nominal matcher and field objects"(original==fresh&&fresh.test==test&&fresh.groups==groups);
 let rules=Before.parse_ignore "base" "*.tmp\n!keep.tmp\n"in let typed:After.rule list=rules in
 require "nominal rules and labels"(typed==rules&&Before.ignore_verdict rules~rel:"base/a.tmp"~is_dir:false=After.ignore_verdict rules~rel:"base/a.tmp"~is_dir:false);
 require "live matching"(old_match.test "aaa"=new_match.test "aaa"&&Before.spans old_match "baaa"=After.spans new_match "baaa");
 allocation "full facade initialization"(fun()->let module M=Before_build.Make()in M.rg)(fun()->let module M=After_build.Make()in M.rg);
 allocation "ignore parsing"(fun()->Before.parse_ignore "base" "*.tmp\n!keep.tmp\n")(fun()->After.parse_ignore "base" "*.tmp\n!keep.tmp\n");
 allocation "ignore verdict"(fun()->Before.ignore_verdict rules~rel:"base/a.tmp"~is_dir:false)(fun()->After.ignore_verdict rules~rel:"base/a.tmp"~is_dir:false);
 allocation "verdict partial"(fun()->Before.ignore_verdict rules~rel:"base/a.tmp")(fun()->After.ignore_verdict rules~rel:"base/a.tmp");
 allocation "word boundary"(fun()->Before.word_ok "abc"(0,3))(fun()->After.word_ok "abc"(0,3));
 allocation "build partial"(fun()->Before.build~syntax:Regex.Ere~fixed:true)(fun()->After.build~syntax:Regex.Ere~fixed:true);
 allocation "spans"(fun()->Before.spans old_match "baaa")(fun()->After.spans new_match "baaa");
 allocation "replacement"(fun()->Before.replace_line old_match "<$1>" "baaa")(fun()->After.replace_line new_match "<$1>" "baaa");
 print_endline "PASS: entire Search API/types/labels, all20 original value objects, real matching/ignore policy and exact initialization/call allocations."
