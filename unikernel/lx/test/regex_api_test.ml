module O=Ocaml_regex_api_reference
module A=Regex_api
module Frozen=Regex_api_adapter
module P=Regex_api
exception Fault of string
let checked=ref 0
let events=ref[]
let serial=ref 0
let fault=ref None
let bad=ref false
let message=Bytes.to_string(Bytes.of_string "borrowed parser error")
let hook=ref(fun (_:string)->())
let raise_bad=ref(fun text->Regex.Bad text)
let emit name args=events:=(name,args):: !events;let at= !serial in incr serial;
 if !fault=Some at then if !bad then raise(!raise_bad message)else raise(Fault name);!hook name
let native()={Regex_parser_adapter.intrinsics with
 Regex_parser.r_nocase=(fun tree->emit "icase"[];Re.no_case tree);
 r_longest=(fun tree->emit "longest"[];Re.longest tree);
 r_literal=(fun text->emit "literal"[text];Re.str text);
 r_sequence=(fun trees->emit "sequence"[string_of_int(List.length trees)];Re.seq trees);
 r_group=(fun tree->emit "group"[];Re.group tree)}
let compiled=Re.compile(Re.str "sentinel")
let observations re=List.map(fun text->match Re.exec_opt re text with
 |None->None|Some group->Some(Array.to_list(Re.Group.all group)))["";"a";"abc";"ABC";"aaa";"a\000b";"sentinel"]
let show=function
 |Regex.Bad text|O.Bad text->"bad:"^text|Fault text->"fault:"^text|error->Printexc.to_string error
let run ?at ?(bad_fault=false) ?(mutate=false) original op icase syntax text=
 events:=[];serial:=0;fault:=at;bad:=bad_fault;raise_bad:=(if original then(fun text->O.Bad text)else(fun text->Regex.Bad text));
 hook:=(if mutate then(fun name->if name="sequence"&&String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'Z')else(fun _->()));
 let native=native()in
 let compile tree=emit "compile"[];if op=3 then compiled else Re.compile tree in
 let result=try Ok(match op with
 |0->let result=if original then O.to_re_with native ~icase syntax text else Regex.to_re_with native ~icase syntax text in
  (match result with Ok(tree,groups)->`Tree(Format.asprintf "%a"Re.pp tree,groups)|Error text->`Error(text,text==message))
 |1|3->if original then(match O.compile_with native ~compile ~icase syntax text with
   |Ok value->`Compiled(value.groups,op<>3||value.re==compiled,observations value.re)|Error text->`Error(text,text==message))
  else(match Regex.compile_with native ~compile ~icase syntax text with
   |Ok value->`Compiled(value.groups,op<>3||value.re==compiled,observations value.re)|Error text->`Error(text,text==message))
 |_->if original then let value=O.fixed_with native ~compile ~icase text in `Compiled(value.groups,value.re==compiled,observations value.re)
  else let value=Regex.fixed_with native ~compile ~icase text in `Compiled(value.groups,value.re==compiled,observations value.re))
 with error->Error(show error)in result,List.rev !events
let compare ?at ?bad_fault ?mutate op icase syntax text=
 let fresh()=Bytes.to_string(Bytes.of_string text)in
 let old=run ?at ?bad_fault ?mutate true op icase syntax(fresh())in
 let current=run ?at ?bad_fault ?mutate false op icase syntax(fresh())in
 incr checked;if old<>current then begin
 Printf.eprintf "regex api mismatch op%d icase%b pattern%S fault%s\n"op icase text(match at with None->"none"|Some n->string_of_int n);
 List.iter(fun(label,(_,events))->Printf.eprintf "%s\n"label;List.iter(fun(n,a)->Printf.eprintf "%s %s\n"n(String.concat","a))events)["old",old;"Source",current];
 failwith "regex wrapper differs"end;
 List.length(snd old)
let offset_run ?at original groups=
 events:=[];serial:=0;fault:=at;bad:=false;hook:=(fun _->());
 let pair=(Sys.opaque_identity 11,Sys.opaque_identity 19)in
 let offset group index=emit "offset"[string_of_int group;string_of_int index];pair in
 let result=try let values=if original then O.offsets offset groups else A.offsets offset groups in
  Ok(values,List.for_all(fun value->value==pair)values)with error->Error(show error)in
 result,List.rev !events
let offsets()=
 List.iter(fun groups->let old=offset_run true groups in
  for at= -1 to List.length(snd old)do
   let test original=offset_run ?at:(if at<0 then None else Some at)original groups in
   incr checked;if test true<>test false then failwith "offset order/fault/tuple identity changed"
  done)[[];[1];[1;2];[1;2;3];[1;2;3;4];List.init 100(fun i->i)];
 let pair=(Sys.opaque_identity 13,Sys.opaque_identity 23)and groups=[1;2;3]in
 let order=ref[]in let offset group index=if index<>0 then failwith "wrong group index";order:=group:: !order;pair in
 let result=A.offsets offset groups in if !order<>[3;2;1]||List.exists(fun found->found!=pair)result then failwith "offset identity/order contract failed";
 let groups=[pair;pair]in
 List.iter(fun map->let result=map(fun value _->value)groups in
  if result==groups||List.tl result==List.tl groups||List.exists(fun found->found!=pair)result then failwith "offset spine/head sharing changed"
 )[O.offsets;A.offsets];
 Printf.printf "PASS: regex offsets retain native callback order, tuple aliases and fault prefixes.\n%!"
let long_offsets amount=
 let groups=List.init amount(fun i->i)and pair=(Sys.opaque_identity 7,Sys.opaque_identity 9)in
 let run original=
  let count=ref 0 in let offset group index=if group<> !count||index<>0 then failwith "long offset callback order";incr count;pair in
  let before=Gc.allocated_bytes()in
  let result=if original then O.offsets offset groups else A.offsets offset groups in
  let allocated=Gc.allocated_bytes()-.before in
  if !count<>amount||List.length result<>amount||not(List.for_all(fun p->p==pair)result)then failwith "long offset map identity/size";
  Printf.printf "offset map %s: %d groups, %.0f bytes allocated\n%!"(if original then "old"else "Source")amount allocated;
  allocated in
 let original=run true and source=run false in
 if source > original +. 65536. then failwith "offset mapping allocated another per-group object"
let exception_identity()=
 List.iter(fun original->
  List.iter(fun phase->
   let error=Failure(Bytes.to_string(Bytes.of_string "physical exception"))in
   let fail _=raise error in
   let native={Regex_parser_adapter.intrinsics with Regex_parser.r_sequence=(fun trees->if phase=0 then fail()else Re.seq trees);
    r_nocase=(fun tree->if phase=1 then fail()else Re.no_case tree);
    r_longest=(fun tree->if phase=2 then fail()else Re.longest tree)}in
   let compile tree=if phase=3 then fail()else Re.compile tree in
   let found=try ignore(if original then(match O.compile_with native ~compile ~icase:true Regex.Ere "a"with Ok _->true|Error _->false)
    else(match Regex.compile_with native ~compile ~icase:true Regex.Ere "a"with Ok _->true|Error _->false));None with error->Some error in
   incr checked;if not(Option.fold ~none:false ~some:(fun found->found==error)found)then failwith "unhandled exception identity changed"
  )[0;1;2;3]
 )[true;false]
type group_handle={number:int;payload:bytes}
let[@inline never] prepare_map_lifetime amount map observed=
 let groups=List.init amount(fun i->{number=i+1;payload=Bytes.make 2048 'a'})in
 let handles=List.map(fun value->let weak=Weak.create 1 in Weak.set weak 0(Some value);weak)groups in
 let pair=(Sys.opaque_identity 2,Sys.opaque_identity 4)in
 let offset group _=let number=group.number in
  Gc.full_major();Gc.full_major();observed:=(number,List.map(fun handle->Weak.check handle 0)handles):: !observed;pair in
 map offset groups
let map_lifetime()=
 List.iter(fun amount->
 let run map=let observed=ref[]in ignore(prepare_map_lifetime amount map observed);List.rev !observed in
 let expected=run O.offsets and actual=run A.offsets in
 if amount=3&&Sys.backend_type=Sys.Native&&expected<>[1,[false;true;true];2,[false;true;true];3,[false;false;false]]then
  failwith "original offset lifetime probe lost sensitivity";
 if expected<>actual then begin
 List.iter(fun(label,events)->List.iter(fun(n,alive)->Printf.eprintf "%s map lifetime%d: %s\n"label n(String.concat","(List.map string_of_bool alive)))events)["old",expected;"Source",actual];
 failwith "offset map retains consumed group handles"end
 )[0;1;2;3;4;5;8];
 Printf.printf "PASS: 7 offset mapping group-handle Weak lifetimes match frozen List.map.\n%!"
let[@inline never] native_lifetime_run original op=
 let weak=Weak.create 1 and observed=ref[]in
 let see phase=Gc.full_major();Gc.full_major();observed:=(phase,Weak.check weak 0):: !observed in
 let native={Regex_parser_adapter.intrinsics with
  Regex_parser.r_sequence=(fun trees->see "sequence";Re.seq trees);
  r_nocase=(fun tree->see "icase";Re.no_case tree);
  r_longest=(fun tree->see "longest";Re.longest tree);
  r_literal=(fun text->see "literal";Re.str text)}in
 Weak.set weak 0(Some native);
 let compile _=see "compile";compiled in
 (match op with
 |0->ignore(if original then O.to_re_with native ~icase:true Regex.Ere "a"else Regex.to_re_with native ~icase:true Regex.Ere "a")
 |1->if original then ignore(O.compile_with native ~compile ~icase:true Regex.Ere "a")else ignore(Regex.compile_with native ~compile ~icase:true Regex.Ere "a")
 |_->if original then ignore(O.fixed_with native ~compile ~icase:true "a")else ignore(Regex.fixed_with native ~compile ~icase:true "a"));
 List.rev !observed
let native_lifetime()=
 List.iter(fun op->let expected=native_lifetime_run true op and actual=native_lifetime_run false op in
 let sensitive=match op with
 |0->["sequence",true;"icase",false]
 |1->["sequence",true;"icase",true;"longest",false;"compile",false]
 |_->["literal",true;"icase",false;"compile",false]in
 if Sys.backend_type=Sys.Native&&expected<>sensitive then failwith "original primitive-capability probe lost sensitivity";
 if expected<>actual then begin
 List.iter(fun(label,values)->List.iter(fun(phase,alive)->Printf.eprintf "%s regex native lifetime %s:%b\n"label phase alive)values)["old",expected;"Source",actual];
 failwith "regex keeps expired native capabilities"end
 )[0;1;2];
 Printf.printf "PASS: 3 regex primitive-capability Weak lifetimes match original wrappers.\n%!"
let public_engine_results()=
 List.iter(fun syntax->List.iter(fun pattern->
  match O.compile syntax pattern,Regex.compile syntax pattern with
  |Ok old,Ok current->List.iter(fun text->incr checked;
    if O.all old text<>Regex.all current text||O.matches old text<>Regex.matches current text then failwith "public Re results changed";
    let view=function None->None|Some group->Some(Array.to_list(Re.Group.all group))in
    List.iter(fun pos->if view(O.exec ~pos old text)<>view(Regex.exec ~pos current text)then failwith "public Re exec changed") [0;String.length text]
   )["";"aaab";"abcABC";"a\000b"]
  |Error old,Error current when old=current->()|_->failwith "public compilation result differs"
 )["";"a";"a*";"a|b";"[a-z]";"\\(a\\)";"(a+)"])[Regex.Bre;Regex.Ere;Regex.Rust]
let primitive_aliases()=
 let tree=Re.str "borrowed-tree"and text=Bytes.to_string(Bytes.make(8*1024*1024)'x')in
 List.iter(fun original->
  let native={Regex_parser_adapter.intrinsics with
   Regex_parser.r_sequence=(fun _->tree);r_literal=(fun borrowed->if borrowed!=text then failwith "literal text copied";tree);
   r_nocase=(fun borrowed->if borrowed!=tree then failwith "case AST copied";borrowed);
   r_longest=(fun borrowed->if borrowed!=tree then failwith "compile AST copied";borrowed)}in
  let ast=if original then O.to_re_with native Regex.Ere "a"else Regex.to_re_with native Regex.Ere "a"in
  (match ast with Ok(found,0)when found==tree->()|_->failwith "parsed AST alias changed");
  let compile borrowed=if borrowed!=tree then failwith "compiler AST copied";compiled in
  let before=Gc.allocated_bytes()in
  let re,groups=if original then let result=O.fixed_with native ~compile ~icase:true text in result.re,result.groups
   else let result=Regex.fixed_with native ~compile ~icase:true text in result.re,result.groups in
  let amount=Gc.allocated_bytes()-.before in
  if re!=compiled||groups<>0||amount>65536. then failwith "fixed literal/compiled alias or allocation changed";
  Printf.printf "fixed literal %s: 8 MiB input, %.0f bytes allocated\n%!"(if original then "old"else "Source")amount
 )[true;false]
let ()=
 if Array.length Sys.argv=3&&Sys.argv.(1)="--long-offsets"then begin long_offsets(int_of_string Sys.argv.(2));exit 0 end;
 offsets();map_lifetime();native_lifetime();
 if Array.length Sys.argv>1 then exit 0;
 public_engine_results();primitive_aliases();exception_identity();
 let patterns=["";"a";"abc";"a*";"(a+)";"\\(a\\)";"a|b";"[a-z]";"(?i)a";"(?:a)";"a{1,3}";"[";"(";"\\1";"a\000b"]in
 List.iter(fun syntax->List.iter(fun icase->List.iter(fun text->for op=0 to 3 do
 let count=compare op icase syntax text in
 for at=0 to count do ignore(compare ~at op icase syntax text);ignore(compare ~at ~bad_fault:true op icase syntax text)done
 done)patterns)[false;true])[Regex.Bre;Regex.Ere;Regex.Rust];
 List.iter(fun syntax->List.iter(fun icase->for op=0 to 3 do ignore(compare ~mutate:true op icase syntax "abc")done)[false;true])[Regex.Bre;Regex.Ere;Regex.Rust];
 let rng=Random.State.make[|0x524547;0x415049|]in
 for _=1 to 1500 do let text=String.init(Random.State.int rng 24)(fun _->"abc.*+?()[]{}\\|^$".[Random.State.int rng 17])in
 ignore(compare(Random.State.int rng 4)(Random.State.bool rng)(List.nth[Regex.Bre;Regex.Ere;Regex.Rust](Random.State.int rng 3))text)done;
 Printf.printf "PASS: %d regex public wrapper/record/error-alias/Re-result/ordered fault comparisons match frozen OCaml.\n%!" !checked

let () =
 let error = Failure "native stage" in
 let emit label value = events := (label,[]) :: !events;value in
 let old = {
  Frozen.parse=(fun () _ -> emit "parse" (17,2));
  icase=(fun _ tree -> emit "icase" tree);prepare=(fun () tree -> emit "prepare" tree);
  literal=(fun _ _ -> emit "literal" 17);compile=(fun _ -> raise error);
  record=(fun tree groups -> emit "record" (tree,groups));
  classify=(fun fault -> emit "classify" (P.Pattern_other fault))
 } in
 let fresh = {
  P.parse=old.parse;icase=old.icase;prepare=old.prepare;literal=old.literal;
  compile_tree=old.compile;record_compiled=old.record;classify=old.classify
 } in
 let trace run =
  events := [];
  let escaped = try ignore (run (P.compile true () "a")); false with actual -> actual == error in
  escaped, List.rev !events
 in
 let expected = trace (Frozen.compiled old) in
 if not (fst expected) || trace (P.compile_checked fresh) <> expected then
  failwith "regex protected the wrong native invocation";
 print_endline "PASS: exact frozen parser/compile failure boundary and exception identity."
