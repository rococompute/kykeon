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
let old_opts bits before after max_count replace =
 let flag n=bits land (1 lsl n)<>0 in
 {O.invert=flag 0;count=flag 1;count_zero=flag 2;count_matches=flag 3;files_with=flag 4;files_without=flag 5;
  max_count;only=flag 6;quiet=flag 7;with_name=flag 8;line_number=flag 9;column=flag 10;vimgrep=flag 11;
  before;after;null=flag 12;heading=flag 13;replace;passthru=flag 14;binary_text=flag 15;binary_skip=flag 16;binary_quiet=flag 17}
let new_opts bits before after max_count replace =
 let flag n=bits land (1 lsl n)<>0 in
 {N.invert=flag 0;count=flag 1;count_zero=flag 2;count_matches=flag 3;files_with=flag 4;files_without=flag 5;
  max_count;only=flag 6;quiet=flag 7;with_name=flag 8;line_number=flag 9;column=flag 10;vimgrep=flag 11;
  before;after;null=flag 12;heading=flag 13;replace;passthru=flag 14;binary_text=flag 15;binary_skip=flag 16;binary_quiet=flag 17}
let phase f =
 try let promise=f() in
   let immediate=match Lwt.state promise with Lwt.Sleep->"pending"|Lwt.Return()->"resolved"|Lwt.Fail _->"rejected" in
   immediate,observe(fun()->Lwt_main.run promise)
 with error -> "thrown",Error(Printexc.to_string error)
let output_compare ?fault ?(binary=false) ?(explicit=false) ?(mode=0) ?(hooks=false) bits before after max_count replace text =
 let base=match N.build ~syntax:Regex.Ere ~fixed:false ~icase:false ~word:false ~line:false ~smart:false [(if bits land 4096<>0 then "(a*)" else "(a+)")] with Ok m->m|Error e->fail e in
 let old_opts=old_opts bits before after max_count replace and new_opts=new_opts bits before after max_count replace in
 let old_state={O.selected=bits land 1<>0;printed_group=bits land 2<>0;first_file=bits land 4=0;errors=bits land 8<>0} in
 let new_state={N.selected=old_state.O.selected;printed_group=old_state.printed_group;first_file=old_state.first_file;errors=old_state.errors} in
 let make_context log mutate =
  let out text=log("out:"^text);mutate();match mode with
   |1->failwith "injected output fault"|2->Lwt.fail(Failure "injected output fault")
   |3|4->let p,w=Lwt.wait()in Lwt.async(fun()->Lwt.bind(Lwt.pause())(fun()->if mode=3 then Lwt.wakeup w ()else Lwt.wakeup_exn w(Failure "injected output fault");Lwt.return_unit));p
   |_->Lwt.return_unit in
  {Cmd.cwd="/";env=[];out;err=(fun text->log("err:"^text);Lwt.return_unit);stdin=(fun()->Lwt.return "");piped=false;
   run=(fun _ ~stdin:_ ~out:_->Lwt.return 0)} in
 O.primitive_trace:=[];O.fault_after:=fault;
 let log_old=O.trace in
 let old_matcher={O.test=(fun line->log_old("select:"^line);if hooks then(old_opts.O.with_name<-not old_opts.with_name;old_state.O.printed_group<-not old_state.printed_group);base.N.test line);
  groups=(fun line->log_old("groups:"^line);base.N.groups line)} in
 let old_ctx=make_context log_old(fun()->if hooks then old_state.O.errors<-not old_state.errors) in
 let old=phase(fun()->if binary then O.search_file old_ctx old_opts old_state old_matcher ~label:"fixture" ~explicit text else O.search_text old_ctx old_opts old_state old_matcher ~label:"fixture" text) in
 let expected= !(O.primitive_trace) in
 let trace=ref [] and remaining=ref fault in
 let log event=trace:=event::!trace;match !remaining with Some 0->failwith "injected search primitive fault"|Some n->remaining:=Some(n-1)|None->()in
 let native=observed_native trace fault in
 (* One shared fault counter covers matcher, format, group and output effects. *)
 let native={native with P.native_offsets=(fun group->log "offset:0";Re.Group.offset group 0);
  native_group=(fun group k->try log("group:"^string_of_int k);Re.Group.get group k with _->"");
  native_integer=(fun text->log("integer:"^text);int_of_string_opt text)}in
 let new_matcher={N.test=(fun line->log("select:"^line);if hooks then(new_opts.N.with_name<-not new_opts.with_name;new_state.N.printed_group<-not new_state.printed_group);base.N.test line);
  groups=(fun line->log("groups:"^line);base.N.groups line)}in
 let new_ctx=make_context log(fun()->if hooks then new_state.N.errors<-not new_state.errors)in
 let spans m line=P.spans native(m.N.groups line)in
 let expand=Search_match_adapter.expand_with native in
 let replace m template line=let groups=m.N.groups line in P.replace_line native(expand template)groups line in
 let search_text=N.search_text_with ~offsets:native.native_offsets ~format:(fun n->log("format:"^string_of_int n);string_of_int n) ~spans ~expand ~replace in
 let fresh=phase(fun()->if binary then N.search_file_with ~search_text ~format:string_of_int ~index:(fun text->String.index text '\000') new_ctx new_opts new_state new_matcher ~label:"fixture" ~explicit text
   else search_text new_ctx new_opts new_state new_matcher ~label:"fixture" text)in
 let states=(old_state.O.selected,old_state.printed_group,old_state.first_file,old_state.errors,old_opts.O.with_name),
  (new_state.N.selected,new_state.printed_group,new_state.first_file,new_state.errors,new_opts.N.with_name)in
 incr checked;
 if old<>fresh || expected<> !trace || fst states<>snd states then
   fail(Printf.sprintf "output bits=%d before=%d after=%d text=%S mode=%d fault=%s"bits before after text mode(match fault with None->"none"|Some n->string_of_int n))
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
 for bits=0 to 16383 do
   output_compare bits 1 1 None (if bits land 8<>0 then Some "[$1]" else None) "a\nb\nb\nb\n aa\nx\na\n"
 done;
 List.iter(fun before->List.iter(fun after->List.iter(fun max_count->List.iter(fun text->
   List.iter(fun bits->output_compare ~hooks:true bits before after max_count(Some "$0:$1")text)
    [0;1;2;8;16;32;64;128;512;1024;2048;8192;16384;32767])
    ["";"a";"b\na\nb\n";"a\n\nb\na"])[None;Some min_int;Some(-1);Some 0;Some 1;Some max_int])
    [min_int;-1;0;1;2;max_int])[min_int;-1;0;1;2;max_int];
 for fault=0 to 30 do List.iter(fun bits->output_compare ~fault ~hooks:true bits 1 2(Some 2)(Some "${1}")"a\nb\na\n") [0;2;8;64;512;1024;2048;8192;32767]done;
 for mode=0 to 4 do List.iter(fun bits->output_compare ~mode ~hooks:true bits 1 1 None None "a\nb\n") [0;2;16;32;128;8192]done;
 for mode=0 to 4 do List.iter(fun explicit->List.iter(fun binary_bits->List.iter(fun bits->
   List.iter(fun text->output_compare ~binary:true ~explicit ~mode ~hooks:true (bits lor binary_bits) 1 1 None None text)
   ["";"a";"b\000b";"a\000a\n";"a\nb\000a\n"])
   [0;1;2;8;16;32;64;128;8192;32767]) [0;32768;65536;131072;196608]) [false;true]done;
 Printf.printf "search: %d matching/replacement result and ordered-primitive/fault comparisons passed\n%!" !checked
