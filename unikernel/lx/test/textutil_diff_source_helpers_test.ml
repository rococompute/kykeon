module P=Textutil_diff_command
module Old=Ocaml_textutil_diff_command_adapter_reference
module D=Textutil_diff_adapter
let ensure message condition=if not condition then failwith message
let make lines missing={D.label="borrowed";lines=Array.of_list lines;missing_nl=missing;time=17.}
let flags={P.strip_cr=false;ignore_case=false;all_space=false;space_change=false;trailing_space=false}
let measure f=Gc.full_major();let before=Gc.allocated_bytes()in let result=f()in Gc.allocated_bytes()-.before,result
let ()=
 List.iter(fun left->List.iter(fun right->List.iter(fun missing->
  let a=make left missing and b=make right(not missing)in
  ensure "changes"(Old.changes flags a b=P.native_changes flags a b);
  List.iter(fun count->ensure "blank"(Old.blank a 0 count=P.native_blank a 0 count))[0;List.length left];
  List.iter(fun unified->let blocks=Old.changes flags a b in
   ensure "render"(Old.render string_of_float unified 3 a b blocks=P.native_render string_of_float unified 3 a b blocks))[false;true]
 )[false;true])[[];["a"];["a";"b"];["b";"a"]])[[];["a"];["a";"b"];["b";"a"]];
 let a=make(List.init 200000(fun _->"line"))false in
 let before,expected=measure(fun()->Old.changes flags a a)in
 let after,actual=measure(fun()->P.native_changes flags a a)in
 ensure "large changes value"(expected=actual);
 Printf.printf "Source changes allocation old=%.0f new=%.0f added=%.0f\n%!"before after(after-.before);
 ensure "changes adds no input-dependent allocation"(after-.before<4096.);
 print_endline "Soma diff native helpers: ok"
