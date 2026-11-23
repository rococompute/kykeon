module O = Ocaml_search_reference
module N = Search
module P = Search_match
let checked = ref 0
let fail message = failwith ("search differential: " ^ message)
let observe f = try Ok (f ()) with error -> Error (Printexc.to_string error)
let signature group = List.init 5 (fun k -> observe(fun()->Re.Group.offset group k,Re.Group.get group k))
let observed_native trace fault =
 let remaining = ref fault in
 let log event = trace := event :: !trace;
   match !remaining with Some 0 -> failwith "injected search primitive fault" | Some n -> remaining := Some(n-1) | None -> () in
 let native=Search_match_adapter.intrinsics in
 {native with
  P.native_pattern=(fun syntax text->log("pattern:"^(match syntax with P.Syntax_bre->"bre"|P.Syntax_ere->"ere"|P.Syntax_rust->"rust")^":"^text);native.native_pattern syntax text);
  native_literal=(fun text->log("literal:"^text);Re.str text);
  native_alternative=(fun patterns->log("alternative:"^string_of_int(List.length patterns));Re.alt patterns);
  native_whole_line=(fun pattern->log "sequence";Re.seq[Re.bos;pattern;Re.eos]);
  native_no_case=(fun pattern->log "no_case";Re.no_case pattern);
  native_longest=(fun pattern->log "longest";Re.longest pattern);
  native_compile=(fun pattern->log "compile";Re.compile pattern);
  native_exec=(fun pos regex text->log(Printf.sprintf "exec:%d:%d" pos(String.length text));Re.exec_opt ~pos regex text);
  native_test=(fun regex text->log("test:"^string_of_int(String.length text));Re.execp regex text);
  native_offsets=(fun group->log "offset:0";Re.Group.offset group 0);
  native_group=(fun group k->try log("group:"^string_of_int k);Re.Group.get group k with _->"");
  native_integer=(fun text->log("integer:"^text);int_of_string_opt text)}
let compare ?fault ?(syntax=Regex.Ere) patterns bits text template =
 let flag n = bits land (1 lsl n) <> 0 in
 let fixed=flag 0 and icase=flag 1 and word=flag 2 and line=flag 3 and smart=flag 4 in
 let old () = match O.build ~syntax ~fixed ~icase ~word ~line ~smart patterns with
  |Error error->Error error
  |Ok m->let test=m.O.test text in let groups=List.map signature(m.groups text) in
    let spans=O.spans m text in let replaced=O.replace_line m template text in Ok(test,groups,spans,replaced) in
 O.primitive_trace:=[];O.fault_after:=fault;
 let before=observe old in let expected= !(O.primitive_trace) in
 let trace=ref [] in let native=observed_native trace fault in
 let fresh () = match Search_match_adapter.build_with native ~syntax ~fixed ~icase ~word ~line ~smart patterns with
  |Error error->Error error
  |Ok m->let test=m.Search_match_adapter.test text in
    let groups=List.map signature(m.groups text) in
    let spans=P.spans native(m.groups text) in
    let replaced=Search_match_adapter.replace_with native m template text in
    Ok(test,groups,spans,replaced) in
 let after=observe fresh in
 incr checked;
 if before<>after || expected<> !trace then fail(Printf.sprintf "patterns=%S bits=%d text=%S template=%S fault=%s" (String.concat ";" patterns) bits text template (match fault with None->"none"|Some k->string_of_int k))
let () =
 List.iter(fun text->let indices=[min_int;-2;-1;0;1;String.length text;String.length text+1;max_int] in
  List.iter(fun start->List.iter(fun ending->incr checked;
   if observe(fun()->O.word_ok text(start,ending))<>observe(fun()->N.word_ok text(start,ending)) then fail "word-boundary native fault")indices)indices)
 ["";"a";"_";"a b";String.init 256 Char.chr];
 let patterns=[[];[""];["a"];["a*"];["x*"];["^";"$"];["a\nb"];["(a*)(b*)"];["[ab]+"];["\\b"];["a";"["];["(";"a"];["A"];["\\(a\\)"];["a|b"]] in
 let texts=["";"a";"b";"aa";"ab";"a b";"ba_";"Aba";"a\nb";"\000a\255";"xabcx"] in
 let templates=["";"x";"$0";"$1:$2:$9";"$$:${0}:${1}";"${-1}:${0x1}:$0x1";"$name $ $";"${unterminated";"$1_0:$1a"] in
 List.iter(fun syntax->List.iter(fun patterns->for bits=0 to 31 do
   List.iter(fun text->List.iter(fun template->compare ~syntax patterns bits text template)templates)texts
 done)patterns)[Regex.Bre;Regex.Ere;Regex.Rust];
 for fault=0 to 45 do compare ~fault ["(a*)";"b"] 4 "a ba a" "<$1>$$${0}" done;
 let large_text=String.make 200000 'a' in
 O.primitive_trace:=[];O.fault_after:=None;
 let old=match O.build ~syntax:Regex.Ere ~fixed:false ~icase:false ~word:false ~line:false ~smart:false ["a"] with Ok m->O.replace_line m "xyz" large_text|Error e->fail e in
 let fresh=match N.build ~syntax:Regex.Ere ~fixed:false ~icase:false ~word:false ~line:false ~smart:false ["a"] with Ok m->N.replace_line m "xyz" large_text|Error e->fail e in
 incr checked;if old<>fresh then fail "large global replacement";
 compare ["a*"] 0 (String.make 1048576 'a') "$0";
 compare ["a"] 0 "a" (String.make 1048576 'x');
 Printf.printf "search: %d matching/replacement result and ordered-primitive/fault comparisons passed\n%!" !checked
