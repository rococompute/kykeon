module R=Ocaml_textutil_reference
module O=Ocaml_textutil_diff_reference
module P=Textutil_diff
module A=Textutil_diff_adapter
let checked=ref 0
let view_original = List.map(function R.Keep(i,j)->`Keep(i,j)|R.Del i->`Del i|R.Ins j->`Ins j)
let view_policy = List.map(function P.Keep(i,j)->`Keep(i,j)|P.Del i->`Del i|P.Ins j->`Ins j)
let arrays : (string array,int array) A.arrays = {
  A.key_length=O.Array.length;key_equal=(fun a i b j -> O.Array.get a i = O.Array.get b j);key_sub=O.Array.sub;
  vector_new=(fun count->O.Array.make count 0);vector_get=O.Array.get;
  vector_set=O.Array.set;vector_sub=O.Array.sub;
}
let capture ?fault original a b =
  O.reset ?fault a b;
  let result=try `Result(if original then view_original(O.myers a b) else view_policy(A.run_with arrays a b))
    with O.Fault->`Fault|Invalid_argument msg->`Invalid msg|Failure msg->`Failure msg|Stack_overflow->`Stack in
  result,List.rev !(O.events)
let check ?fault a b =
  let expected=capture ?fault true a b in let actual=capture ?fault false a b in
  incr checked;
  if expected<>actual then begin
    Printf.eprintf "Myers mismatch #%d fault=%s a=[%s] b=[%s]\n" !checked
      (match fault with None->"none"|Some n->string_of_int n)
      (String.concat ";"(Array.to_list(Array.map(Printf.sprintf "%S")a)))
      (String.concat ";"(Array.to_list(Array.map(Printf.sprintf "%S")b)));
    let dump (result,events)=
      Printf.eprintf "result=%s\n"(match result with
      |`Result edits->String.concat ","(List.map(function `Keep(i,j)->Printf.sprintf "K%d:%d"i j|`Del i->"D"^string_of_int i|`Ins j->"I"^string_of_int j)edits)
      |`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack");
      List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int args)))events in
    dump expected;dump actual;failwith "Myers differs from original"
  end
let same label expected actual = incr checked;if expected<>actual then failwith("Diff differs: "^label^" #"^string_of_int !checked)
let line_arrays : string array A.lines = {A.line_length=O.Array.length;line_get=O.Array.get}
let file label text missing time : R.dfile = {label;lines=Array.of_list text;missing_nl=missing;time}
let adapter_file file : A.dfile = {label=file.R.label;lines=file.lines;missing_nl=file.missing_nl;time=file.time}
let format_capture ?fault original unified context a b blocks =
  O.reset ?fault a.R.lines b.R.lines;
  let result=try `Result(if original then
    if unified then O.format_unified ~context a b blocks else O.format_normal a b blocks
    else if unified then A.format_unified_with line_arrays O.iso_time ~context (adapter_file a) (adapter_file b) blocks
    else A.format_normal_with line_arrays (adapter_file a) (adapter_file b) blocks)
    with O.Fault->`Fault|Invalid_argument msg->`Invalid msg|Failure msg->`Failure msg|Stack_overflow->`Stack in
  result,List.rev !(O.events)
let format_check ?fault unified context a b blocks =
  let expected=format_capture ?fault true unified context a b blocks in
  let actual=format_capture ?fault false unified context a b blocks in
  incr checked;if expected<>actual then begin
    Printf.eprintf "Format mismatch #%d unified=%b context=%d blocks=%s\n" !checked unified context
      (String.concat ";"(List.map(fun(a,b,c,d)->Printf.sprintf "%d,%d,%d,%d"a b c d)blocks));
    let dump(result,events)=Printf.eprintf "result=%s\n"(match result with `Result s->Printf.sprintf "%S"s|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack");
      List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int args)))events in
    dump expected;dump actual;failwith "diff formatting differs"
  end
let rec sequences size = if size=0 then [[]] else
  let shorter=sequences(size-1)in []::List.concat_map(fun prefix->List.map(fun c->c::prefix)["a";"b"])shorter
let ()=
  let examples=List.map Array.of_list(sequences 5)in
  List.iter(fun a->List.iter(check a)examples)examples;
  List.iter(fun(a,b)->
    check a b;
    let _,events=capture true a b in
    for fault=0 to List.length events do check ~fault a b done
  ) [ [||],[||];[|"a"|],[||];[||],[|"a"|];[|"a"|],[|"b"|];
      [|"a";"b";"a";"b"|],[|"b";"a";"b";"a"|];
      [|"same";"a";"b";"same"|],[|"same";"b";"a";"same"|];
      [|"a";"a";"a";"b"|],[|"b";"a";"a";"a"|] ];
  let rng=Random.State.make[|0x44494646;0x534f4d41|]in
  let words=[|"";"a";"b";"c";"same";"a\000";"\255";"x\r"|]in
  let array()=Array.init(Random.State.int rng 45)(fun _->words.(Random.State.int rng(Array.length words)))in
  for i=0 to 4999 do
    let a=array()and b=array()in check a b;
    if i mod 20=0 then begin
      let _,events=capture true a b in
      List.iter(fun fault->check ~fault a b)[0;1;2;3;10;List.length events/2;List.length events-1;List.length events]
    end
  done;
  let common=Array.init 100000(fun i->string_of_int i)in
  check common common;
  let left=Array.append common [|"old"|]and right=Array.append common[|"new"|]in check left right;
  check [||] common;check common [||];
  check (Array.append [|"old"|]common) (Array.append [|"new"|]common);
  let generic a b =
    let cap f=try `Result(f())with Invalid_argument msg->`Invalid msg in
    same "generic key equality" (cap(fun()->view_original(R.myers a b))) (cap(fun()->view_policy(A.myers a b)))in
  generic [|1;2;1|][|2;1;2|];generic [|Some 1;None|][|None;Some 1|];
  generic [|nan;0.;infinity|][|nan;-0.;neg_infinity|];
  let f x=x in generic [|f|][|f|];
  let old=List.init 14(fun i->"old"^string_of_int i)and new_=List.init 15(fun i->"new"^string_of_int i)in
  let blocks_examples=[[];[0,1,0,1];[0,0,0,1];[0,1,0,0];[1,2,1,3;7,1,8,2];[1,1,1,1;3,1,3,1;10,2,10,2];
    [13,1,14,1];[-1,1,0,1];[0,1,-1,1];[max_int,1,0,0];[min_int,1,0,0];[0,0,max_int,1];
    [0,-1,0,1];[1,-1,1,1];[0,0,0,0]]in
  List.iter(fun missing_a->List.iter(fun missing_b->
    let a=file "old\tlabel" old missing_a 1700000000.25 and b=file "new\nlabel" new_ missing_b 1700000001.5 in
    List.iter(fun blocks->
      format_check false 0 a b blocks;
      List.iter(fun context->format_check true context a b blocks)[-4;-1;0;1;2;3;10;max_int;min_int]
    )blocks_examples
  )[false;true])[false;true];
  let a=file "a" old true 0. and b=file "b" new_ true 1. in
  List.iter(fun unified->List.iter(fun blocks->
    let _,events=format_capture true unified 2 a b blocks in
    for fault=0 to List.length events do format_check ~fault unified 2 a b blocks done
  ) [[0,1,0,1];[1,2,1,3;7,1,8,2];[-1,1,0,1];[0,1,-1,1]])[false;true];
  let edits=[R.Keep(-1,0);R.Keep(2,3);R.Keep(max_int,min_int);R.Del 0;R.Del(-1);R.Ins 0;R.Ins max_int]in
  let rec edit_sequences size=if size=0 then [[]]else
    let smaller=edit_sequences(size-1)in []::List.concat_map(fun rest->List.map(fun e->e::rest)edits)smaller in
  List.iter(fun edits->let policy=List.map(function R.Keep(i,j)->P.Keep(i,j)|R.Del i->P.Del i|R.Ins j->P.Ins j)edits in
    same "blocks" (R.blocks edits) (A.blocks policy)
  )(edit_sequences 4);
  List.iter(fun start->List.iter(fun count->
    same "range-u"(R.range_u start count)(A.range_u start count);
    same "range-n"(R.range_n start count)(A.range_n start count)
  )[min_int;-2;-1;0;1;2;max_int])[min_int;-2;-1;0;1;2;max_int];
  for flags=0 to 31 do
    let has bit=flags land(1 lsl bit)<>0 in
    let policy:P.key_options={P.strip_cr=has 0;ignore_case=has 1;all_space=has 2;space_change=has 3;trailing_space=has 4}in
    let opts=List.filter_map(fun(bit,name)->if has bit then Some(name,None)else None)[0,"strip-trailing-cr";1,"i";2,"w";3,"b";4,"Z"]in
    List.iter(fun text->same "normalize"(O.normalize_key opts text)(P.normalize_key policy text))
      ["";"\r";"A\t B \r";"\000\255A\r";"  a  b ";"\t\t";"x\011\012y"];
    for a=0 to 255 do for b=0 to 255 do
      let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in
      same "normalize byte-pair"(O.normalize_key opts text)(P.normalize_key policy text)
    done done
  done;
  for _=1 to 1000 do
    let a=array()and b=array()in
    let blocks=R.blocks(R.myers a b)in
    let left=file "left"(Array.to_list a)(Random.State.bool rng)1700000000.123 and right=file "right"(Array.to_list b)(Random.State.bool rng)(-0.5)in
    format_check false 0 left right blocks;
    format_check true (Random.State.int rng 12-3) left right blocks
  done;
  let large_old=file "large-old"(Array.to_list common)true 0. and large_new=file "large-new"["replacement"]false 1. in
  format_check false 0 large_old large_new [0,Array.length common,0,1];
  let large_changed=file "large-new"("replacement"::List.tl(Array.to_list common))true 1. in
  format_check true 100000 large_old large_changed [0,1,0,1];
  Printf.printf "PASS: %d Myers edit/block/normalization/format comparisons and exact native array/time traces match original OCaml, including exhaustive ambiguous paths, snapshots, repeated keys, fault prefixes, signed ranges and large common regions.\n" !checked
