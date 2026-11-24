module R=Ocaml_textutil_reference
module O=Ocaml_textutil_diff_reference
module P=Textutil_diff
module Frozen=Textutil_diff_adapter
let checked=ref 0
let view_original = List.map(function R.Keep(i,j)->`Keep(i,j)|R.Del i->`Del i|R.Ins j->`Ins j)
let view_policy = List.map(function P.Keep(i,j)->`Keep(i,j)|P.Del i->`Del i|P.Ins j->`Ins j)
let frozen_arrays : (string array,int array) Frozen.arrays = {
  Frozen.key_length=O.Array.length;key_equal=(fun a i b j -> O.Array.get a i = O.Array.get b j);key_sub=O.Array.sub;
  vector_new=(fun count->O.Array.make count 0);vector_get=O.Array.get;
  vector_set=O.Array.set;vector_sub=O.Array.sub;
}
let arrays : (string array,int array) P.arrays = {
  P.key_length=frozen_arrays.key_length;key_equal=frozen_arrays.key_equal;key_sub=frozen_arrays.key_sub;
  vector_new=frozen_arrays.vector_new;vector_get=frozen_arrays.vector_get;
  vector_set=frozen_arrays.vector_set;vector_sub=frozen_arrays.vector_sub;
}
let capture ?fault original a b =
  O.reset ?fault a b;
  let result=try `Result(match original with
    | `Original -> view_original (O.myers a b)
    | `Frozen -> view_policy (Frozen.run_with frozen_arrays a b)
    | `Generated -> view_policy (P.run_with arrays a b))
    with O.Fault->`Fault|Invalid_argument msg->`Invalid msg|Failure msg->`Failure msg|Stack_overflow->`Stack in
  result,List.rev !(O.events)
let check ?fault a b =
  let expected=capture ?fault `Original a b in let actual=capture ?fault `Generated a b in
  if capture ?fault `Frozen a b <> actual then failwith "generated Myers differs from frozen adapter";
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
let line_arrays : string array P.lines = {P.line_length=O.Array.length;line_get=O.Array.get}
let frozen_line_arrays : string array Frozen.lines = {Frozen.line_length=O.Array.length;line_get=O.Array.get}
let file label text missing time : R.dfile = {label;lines=Array.of_list text;missing_nl=missing;time}
let adapter_file file : Frozen.dfile = {label=file.R.label;lines=file.lines;missing_nl=file.missing_nl;time=file.time}
let format_capture ?fault original unified context a b blocks =
  O.reset ?fault a.R.lines b.R.lines;
  let result=try `Result(match original with
    | `Original ->
      if unified then O.format_unified ~context a b blocks else O.format_normal a b blocks
    | `Frozen ->
      if unified then Frozen.format_unified_with frozen_line_arrays O.iso_time ~context (adapter_file a) (adapter_file b) blocks
      else Frozen.format_normal_with frozen_line_arrays (adapter_file a) (adapter_file b) blocks
    | `Generated ->
      if unified then Textutil_diff_format.format_unified_with line_arrays O.iso_time context (adapter_file a) (adapter_file b) blocks
      else Textutil_diff_format.format_normal_with line_arrays (adapter_file a) (adapter_file b) blocks)
    with O.Fault->`Fault|Invalid_argument msg->`Invalid msg|Failure msg->`Failure msg|Stack_overflow->`Stack in
  result,List.rev !(O.events)
let format_check ?fault unified context a b blocks =
  let expected=format_capture ?fault `Original unified context a b blocks in
  let actual=format_capture ?fault `Generated unified context a b blocks in
  if format_capture ?fault `Frozen unified context a b blocks <> actual then
    failwith "generated formatting differs from frozen adapter";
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
    let _,events=capture `Original a b in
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
      let _,events=capture `Original a b in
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
    same "generic key equality" (cap(fun()->view_original(R.myers a b))) (cap(fun()->view_policy(P.myers a b)))in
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
    let _,events=format_capture `Original unified 2 a b blocks in
    for fault=0 to List.length events do format_check ~fault unified 2 a b blocks done
  ) [[0,1,0,1];[1,2,1,3;7,1,8,2];[-1,1,0,1];[0,1,-1,1]])[false;true];
  let edits=[R.Keep(-1,0);R.Keep(2,3);R.Keep(max_int,min_int);R.Del 0;R.Del(-1);R.Ins 0;R.Ins max_int]in
  let rec edit_sequences size=if size=0 then [[]]else
    let smaller=edit_sequences(size-1)in []::List.concat_map(fun rest->List.map(fun e->e::rest)edits)smaller in
  List.iter(fun edits->let policy=List.map(function R.Keep(i,j)->P.Keep(i,j)|R.Del i->P.Del i|R.Ins j->P.Ins j)edits in
    same "blocks" (R.blocks edits) (P.native_blocks policy)
  )(edit_sequences 4);
  List.iter(fun start->List.iter(fun count->
    same "range-u"(R.range_u start count)(P.native_range_u start count);
    same "range-n"(R.range_n start count)(P.native_range_n start count)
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

let record_weak weak events stage =
  Gc.full_major ();
  events := (stage, List.map (fun slot -> Weak.check slot 0) weak) :: !events

let same_trace name expected actual =
  if expected <> actual then begin
    let describe trace = String.concat ", " (List.map (fun (stage, live) ->
      stage ^ "=" ^ String.concat "/" (List.map string_of_bool live)) trace) in
    Printf.eprintf "Frozen %s: %s\nGenerated %s: %s\n"
      name (describe expected) name (describe actual);
    failwith ("diff " ^ name ^ " lifetime differs")
  end

let[@inline never] key_array_trace generated =
  let left = Weak.create 1 and right = Weak.create 1 in
  let events = ref [] in
  let probe = record_weak [left; right] events in
  let frozen = {
    Frozen.key_length = (fun keys -> probe "length"; Array.length keys);
    key_equal = (fun a i b j -> probe "compare"; a.(i) = b.(j));
    key_sub = (fun keys start count -> probe "slice"; Array.sub keys start count);
    vector_new = (fun count -> probe "new frontier"; Array.make count 0);
    vector_get = Array.get;
    vector_set = Array.set;
    vector_sub = Array.sub;
  } in
  let arrays = {
    P.key_length=frozen.key_length; key_equal=frozen.key_equal; key_sub=frozen.key_sub;
    vector_new=frozen.vector_new; vector_get=frozen.vector_get; vector_set=frozen.vector_set;
    vector_sub=frozen.vector_sub;
  } in
  let[@inline never] launch () =
    let make middle = Array.init 3 (function 0 -> "start" | 1 -> middle | _ -> "end") in
    let a = make "old" and b = make "new" in
    Weak.set left 0 (Some a);
    Weak.set right 0 (Some b);
    if generated then P.run_with arrays a b else Frozen.run_with frozen a b
  in
  if launch () <> [P.Keep (0,0); P.Del 1; P.Ins 1; P.Keep (2,2)] then
    failwith "unexpected borrowed key fixture edits";
  probe "returned";
  List.rev !events

let[@inline never] render_callback_trace generated =
  let callable_owner = Weak.create 1 in
  let events = ref [] in
  let probe = record_weak [callable_owner] events in
  let left_rows = [|"abc"|] and right_rows = [|"def"|] in
  let expected_order = ref [] in
  let copied_path = Bytes.of_string "borrowed-new-time" in
  let old_time = 209.125 and new_time = 211.5 in
  let line_length rows =
    if rows != left_rows && rows != right_rows then failwith "diff copied provider's line array";
    probe "line length";
    Array.length rows in
  let line_get rows position =
    if rows != left_rows && rows != right_rows then failwith "diff copied provider's line array";
    probe "line read";
    Array.get rows position in
  let a : Frozen.dfile = {label="old";lines=left_rows;missing_nl=false;time=old_time}
  and b : Frozen.dfile = {label="new";lines=right_rows;missing_nl=true;time=new_time} in
  let[@inline never] launch () =
    let marker = Bytes.create 257 in
    Weak.set callable_owner 0 (Some marker);
    let iso_time time =
      ignore (Sys.opaque_identity marker);
      probe "timestamp";
      expected_order := time :: !expected_order;
      if time = new_time then Bytes.unsafe_to_string copied_path
      else (Bytes.set copied_path 0 'B'; "old-time")
    in
    if generated then Textutil_diff_format.format_unified_with
      {P.line_length;line_get} iso_time 1 a b [0,1,0,1]
    else Frozen.format_unified_with
      {Frozen.line_length;line_get} iso_time ~context:1 a b [0,1,0,1]
  in
  let result = launch () in
  if !expected_order <> [old_time;new_time] ||
     not (String.starts_with ~prefix:"--- old\told-time\n+++ new\tBorrowed-new-time\n" result)
  then failwith "diff timestamp order or borrowed timestamp mutation changed";
  probe "returned";
  List.rev !events

let () =
  same_trace "old/new key arrays" (key_array_trace false) (key_array_trace true);
  same_trace "timestamp callback" (render_callback_trace false) (render_callback_trace true);
  print_endline "PASS: frozen and generated key-array, line-array and timestamp callback identities and Weak phases match"
