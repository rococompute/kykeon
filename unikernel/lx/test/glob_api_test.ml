module O=Ocaml_glob_api_reference
module A=Glob_api
let checked=ref 0
let view value=match value with None->None|Some(pred,index)->Some(index,List.init 256(fun i->pred(Char.chr i)))
let run ?at ?(fake=false) ?(size=0) original pattern index=
 O.events:=[];O.serial:=0;O.fault:=at;O.expected:=pattern;O.fake:=fake;O.size:=size;
 let result=try let value=if original then O.bracket pattern index
  else A.bracket_with invalid_arg O.String.length O.Policy.bracket pattern index in
  Ok(view value,value==O.returned,(match value with Some pair->pair==O.preset|_->false))
 with error->Error(Printexc.to_string error)in result,List.rev !(O.events)
let compare ?at ?fake ?size pattern index=
 let old=run ?at ?fake ?size true pattern index and current=run ?at ?fake ?size false pattern index in
 incr checked;if old<>current then begin Printf.eprintf "glob api mismatch pattern%S index%d\n"pattern index;failwith "glob guard differs"end;
 List.length(snd old)
let ()=
 let words=[min_int;min_int+1;-1;0;1;2;3;4;5;6;4096;max_int]in
 List.iter(fun pattern->List.iter(fun index->let amount=compare pattern index in
  for at=0 to amount do ignore(compare ~at pattern index)done
 )[min_int;-1;0;1;2;3;4;5;6;7;max_int])
 ["";"[a]";"[!a-z]";"[a-z]tail";"[[:alpha:]]";"[";"[]";"abc";"a\000b";"[\\]]"];
 List.iter(fun size->List.iter(fun index->let amount=compare ~fake:true ~size "borrowed"index in
  for at=0 to amount do ignore(compare ~at ~fake:true ~size "borrowed"index)done
 )words)words;
 let rng=Random.State.make[|0x474c4f42;0x415049|]in
 for _=1 to 1000 do let pattern=String.init(Random.State.int rng 40)(fun _->Char.chr(Random.State.int rng 256))in
 ignore(compare pattern(Random.State.int rng 50-5))done;
 let huge=Bytes.to_string(Bytes.make(8*1024*1024)'x')in
 List.iter(fun original->List.iter(fun index->
  let before=Gc.allocated_bytes()in
  let result=try ignore(if original then O.bracket huge index else A.bracket_with invalid_arg O.String.length O.Policy.bracket huge index);"ok"with Invalid_argument text->text in
  let allocated=Gc.allocated_bytes()-.before in
  if allocated>65536.||(index<0&&result<>"glob bracket index")then failwith "glob rejected index copied input or changed fault";
  Printf.printf "glob guard %s: 8 MiB input index%d, %.0f bytes allocated\n%!"(if original then "old"else "Source")index allocated
 )[-1;String.length huge;max_int])[true;false];
 List.iter(fun pattern->List.iter(fun index->
  let public=try Ok(view(Glob.bracket pattern index))with error->Error(Printexc.to_string error)in
  O.fake:=false;O.fault:=None;
  let reference=try Ok(view(O.bracket pattern index))with error->Error(Printexc.to_string error)in
  incr checked;if public<>reference then failwith "public Glob bracket guard differs"
 )[-1;0;1;3;String.length pattern])["";"[a-z]";"[!x]";"[[:digit:]]"];
 Printf.printf "PASS: %d glob signed-guard/parser/alias/order/fault comparisons match frozen OCaml.\n%!" !checked

let () =
 let module Original = Ocaml_glob_public_reference in
 assert (Glob.class_pred == Original.class_pred && Glob.lower == Original.lower);
 assert (Glob.is_pattern == Original.is_pattern);
 let cases = ref 0 in
 let patterns = [""; "*"; "a*"; "a?"; "a/b"; "a*b"; "a[bc]"; "[!a]"; "[[:digit:]]"; "**/b"] in
 let examples = [""; "a"; "A"; "axb"; "AXb"; "a/b"; "abc"; "1"; "a\000b"] in
 List.iter (fun pattern -> List.iter (fun value ->
   assert (Glob.matches pattern value = Original.matches pattern value);
   List.iter (fun slash -> List.iter (fun icase ->
     let match_compiled = Glob.matches ?slash ?icase pattern in
     let match_original = Original.matches ?slash ?icase pattern in
     assert (match_compiled value = match_original value);
     incr cases
   ) [None; Some false; Some true]) [None; Some false; Some true];
   let value = Bytes.to_string (Bytes.of_string value) in
   List.iter (fun longest ->
     let check strip reference =
       let current = strip ~longest pattern value in
       let old = reference ~longest pattern value in
       assert (current = old && (current == value) = (old == value));
       incr cases
     in
     check Glob.strip_prefix Original.strip_prefix;
     check Glob.strip_suffix Original.strip_suffix
   ) [false; true]
 ) examples) patterns;
 Printf.printf "PASS: %d public Glob optional/labelled match and strip comparisons.\n%!" !cases
