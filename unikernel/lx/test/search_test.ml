module O = Ocaml_search_reference
module N = Search
module P = Search_match
module A = Search_match_adapter
module S = Search_match_native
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
 let run frozen =
  let trace=ref [] in let native=observed_native trace fault in
  let fresh () =
   if frozen then begin
    match A.build_with native ~syntax ~fixed ~icase ~word ~line ~smart patterns with
    |Error error->Error error
    |Ok m->
      let test=m.A.test text in
      let groups=List.map signature(m.groups text) in
      let spans=P.spans native(m.groups text) in
      let replaced=A.replace_with native m template text in
      Ok(test,groups,spans,replaced)
   end else begin
    match S.build_with native ~syntax ~fixed ~icase ~word ~line ~smart patterns with
    |Error error->Error error
    |Ok (m:N.matcher)->
      let test=m.test text in
      let groups=List.map signature(m.groups text) in
      let spans=P.spans native(m.groups text) in
      let replaced=S.replace_with native m template text in
      Ok(test,groups,spans,replaced)
   end in
  let result=observe fresh in result,!trace in
 let frozen=run true and after,trace=run false in
 if frozen<>(before,expected) then fail "frozen matcher differs from independent original";
 incr checked;
 if before<>after || expected<>trace then fail(Printf.sprintf "patterns=%S bits=%d text=%S template=%S fault=%s" (String.concat ";" patterns) bits text template (match fault with None->"none"|Some k->string_of_int k))
let old_opts bits before after max_count replace =
 let flag n=bits land (1 lsl n)<>0 in
 {O.invert=flag 0;count=flag 1;count_zero=flag 2;count_matches=flag 3;files_with=flag 4;files_without=flag 5;
  max_count;only=flag 6;quiet=flag 7;with_name=flag 8;line_number=flag 9;column=flag 10;vimgrep=flag 11;
  before;after;null=flag 12;heading=flag 13;replace;passthru=flag 14;binary_text=flag 15;binary_skip=flag 16;binary_quiet=flag 17}
let new_opts bits before after max_count replace : N.opts =
 let flag n=bits land (1 lsl n)<>0 in
 {invert=flag 0;count=flag 1;count_zero=flag 2;count_matches=flag 3;files_with=flag 4;files_without=flag 5;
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
 let new_state : N.state = {selected=old_state.O.selected;printed_group=old_state.printed_group;first_file=old_state.first_file;errors=old_state.errors} in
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
 let new_matcher={N.test=(fun line->log("select:"^line);if hooks then(new_opts.with_name<-not new_opts.with_name;new_state.printed_group<-not new_state.printed_group);base.N.test line);
  groups=(fun line->log("groups:"^line);base.N.groups line)}in
 let new_ctx=make_context log(fun()->if hooks then new_state.errors<-not new_state.errors)in
 let spans m line=P.spans native(m.N.groups line)in
 let expand=S.expand_with native in
 let replace m template line=let groups=m.N.groups line in P.replace_line native(expand template)groups line in
 let search_text=N.search_text_with ~offsets:native.native_offsets ~format:(fun n->log("format:"^string_of_int n);string_of_int n) ~spans ~expand ~replace in
 let fresh=phase(fun()->if binary then N.search_file_with search_text string_of_int (fun text->String.index text '\000') new_ctx new_opts new_state new_matcher "fixture" explicit text
   else search_text new_ctx new_opts new_state new_matcher ~label:"fixture" text)in
 let states=(old_state.O.selected,old_state.printed_group,old_state.first_file,old_state.errors,old_opts.O.with_name),
  (new_state.selected,new_state.printed_group,new_state.first_file,new_state.errors,new_opts.with_name)in
 incr checked;
 if old<>fresh || expected<> !trace || fst states<>snd states then
   fail(Printf.sprintf "output bits=%d before=%d after=%d text=%S mode=%d fault=%s"bits before after text mode(match fault with None->"none"|Some n->string_of_int n))
let selector_compare ?fault base text rel is_dir gcase globs iglobs wanted excluded =
 let old_rules=O.parse_ignore base text and new_rules=N.parse_ignore base text in
 let old_shape=List.map(fun r->r.O.pat,r.neg,r.dir_only,r.anchored,r.base)old_rules in
 let new_shape=List.map(fun r->r.N.pat,r.neg,r.dir_only,r.anchored,r.base)new_rules in
 if old_shape<>new_shape then fail("ignore-rule parsing " ^ text);
 let old_globs=O.rg_glob_rules gcase globs iglobs and new_globs=Search_select.glob_rules gcase globs iglobs in
 if old_globs<>List.map(fun r->r.Search_select.glob_pattern,r.glob_negated,r.glob_icase)new_globs then fail "glob-rule parsing";
 O.primitive_trace:=[];O.fault_after:=fault;
 let old=observe(fun()->let ignored=O.ignore_verdict old_rules ~rel ~is_dir in
  let file=O.rg_file_ok old_globs wanted excluded rel in let dir=O.rg_dir_ok old_globs rel in
  let grep=O.grep_file_ok wanted excluded rel in ignored,file,dir,grep)in
 let expected= !(O.primitive_trace)in
 let trace=ref [] and remaining=ref fault in
 let log event=trace:=event::!trace;match !remaining with Some 0->failwith "injected search primitive fault"|Some n->remaining:=Some(n-1)|None->()in
 let native={Search_select.native_glob=(fun slash icase pattern path->log(Printf.sprintf "glob:%b:%b:%s:%s"slash icase pattern path);Glob.matches ~slash ~icase pattern path);
  native_basename=(fun path->log("basename:"^path);Filename.basename path)}in
 let frozen=observe(fun()->let ignored=Search_select_adapter.ignore_verdict_with native new_rules ~rel ~is_dir in
  let file=Search_select_adapter.file_ok_with native new_globs wanted excluded rel in
  let dir=Search_select_adapter.dir_ok_with native new_globs rel in
  let grep=Search_select_adapter.grep_file_ok_with native wanted excluded rel in ignored,file,dir,grep)in
 if old<>frozen || expected<> !trace then fail "frozen selection changed from original";
 trace:=[];remaining:=fault;
 let fresh=observe(fun()->let ignored=Search_select.ignore_verdict native new_rules rel is_dir in
  let file=Search_select.file_ok native new_globs wanted excluded rel in
  let dir=Search_select.dir_ok native new_globs rel in
  let grep=Search_select.grep_file_ok native wanted excluded rel in ignored,file,dir,grep)in
 (match fault,old with
 | None,Ok(ignored,_,_,_) when N.ignore_verdict new_rules ~rel ~is_dir<>ignored ->
   fail "public labelled ignore verdict changed"
 | _ -> ());
 incr checked;if old<>fresh || expected<> !trace then fail(Printf.sprintf "selection base=%S text=%S rel=%S"base text rel)
let option_compare ?fault opts =
 let shape q=Search_options_adapter.syntax q.Search_options.match_syntax,q.match_fixed,q.match_icase,q.match_word,q.match_line,q.match_smart in
 if O.grep_match_options opts<>shape(Search_options.grep_matching opts) || O.rg_match_options opts<>shape(Search_options.rg_matching opts) then fail "ordered matching options";
 let check old_options new_options =
  O.primitive_trace:=[];O.fault_after:=fault;
  let old=observe(fun()->Marshal.to_string(old_options opts)[])in let expected= !(O.primitive_trace)in
  let trace=ref [] and remaining=ref fault in
  let log event=trace:=event::!trace;match !remaining with Some 0->failwith "injected search primitive fault"|Some n->remaining:=Some(n-1)|None->()in
  let native={Search_command.native_integer=(fun text->log("integer:"^text);int_of_string_opt text);
   native_context=(fun key default->log("context:"^key);Cmd.int_value opts key ~default)}in
  let fresh=observe(fun()->Marshal.to_string(Search_command_native.configured_options (new_options native opts) false)[])in
  incr checked;if old<>fresh || expected<> !trace then fail "output option values/native conversion order"
 in check O.grep_output_options Search_command.grep_output;check O.rg_output_options Search_command.rg_output;
 List.iter(fun from_files->List.iter(fun operands->List.iter(fun list_files->
  let explicit=Cmd.values opts "e" @ from_files in
  let expected=if list_files || explicit<>[] || Cmd.has opts "f" then explicit,operands else match operands with p::r->[p],r|[]->[],[]in
  if Search_options.choose_patterns list_files opts from_files operands<>expected then fail "pattern operands")
  [false;true])[[];["operand";"file"]])[[];["from file"]]

(* Large kept match lists exercise the original full List.length call in
   the count branch, rather than merely a long unmatched input string. *)
let output_span_stress amount =
 let group=Re.exec(Re.compile(Re.str "x"))"x"in
 let groups=List.init amount(fun _->group)in
 let run original mode limited =
  let selected=ref false and current_selection=ref(fun()->false)and events=ref[]in
  let note name text=events:=(name,text):: !events in
  let ctx:Cmd.ctx={cwd="/";env=[];piped=false;
   out=(fun text->note "out"(text^":"^string_of_bool(!current_selection()));match mode with
    |1->raise(Failure "stress-output")|2->Lwt.fail(Failure "stress-output")
    |3->let p,_=Lwt.task()in Lwt.on_cancel p(fun()->note "cancel"text);p|_->Lwt.return_unit);
   err=(fun _->assert false);stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
  let finish f get_selected =
   let result=try let promise=f()in selected:=get_selected();
    let phase=match Lwt.state promise with Lwt.Return _->"returned"|Lwt.Fail _->"rejected"|Lwt.Sleep->"pending"in
    (if mode=3 then Lwt.cancel promise);
    phase,(try Lwt_main.run promise;"ok"with e->Printexc.to_string e)
   with e->selected:=get_selected();"thrown",Printexc.to_string e in
   result,!selected,List.rev !events in
  let max_count=if limited then Some 0 else None in
  if original then begin
   let opts=old_opts ((1 lsl 1)lor(1 lsl 3))0 0 max_count None in
   let state:O.state={selected=false;printed_group=false;first_file=true;errors=false}in
   current_selection:=(fun()->state.selected);
   let matcher:O.matcher={test=(fun _->note "select""x";true);groups=(fun _->note "groups""x";groups)}in
   O.primitive_trace:=[];O.fault_after:=None;O.primitive_enabled:=(fun name->not(String.starts_with ~prefix:"offset:"name));
   let result=finish(fun()->O.search_text ctx opts state matcher ~label:"fixture""x")(fun()->state.selected)in
   O.primitive_enabled:=(fun _->true);result
  end else begin
   let opts=new_opts ((1 lsl 1)lor(1 lsl 3))0 0 max_count None in
   let state:N.state={selected=false;printed_group=false;first_file=true;errors=false}in
   current_selection:=(fun()->state.selected);
   let matcher:N.matcher={test=(fun _->note "select""x";true);groups=(fun _->note "groups""x";groups)}in
   finish(fun()->N.search_text ctx opts state matcher ~label:"fixture""x")(fun()->state.selected)
  end in
 List.iter(fun limited->for mode=0 to 3 do
  let expected=run true mode limited and actual=run false mode limited in
  incr checked;if expected<>actual then fail "large span count/state/output phase differs"
 done)[false;true];
 Printf.printf "PASS: %d retained match spans preserve full count, selection and output fault/cancellation phases.\n%!"amount
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--large-spans"then begin output_span_stress(int_of_string Sys.argv.(2));exit 0 end
let () =
 output_span_stress 200000;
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
 let ignore_texts=["";"#comment";"a";"a ";"a\\ ";"a\\  ";"a\r";"a\r  ";"a  \r";"!a";"!!a";"\\!a";"\\#a";"/a/";"src/**\n!src/a\n*.txt/";"/\n//\n!\n#\n\r\n"]in
 List.iter(fun base->List.iter(fun text->List.iter(fun rel->List.iter(fun is_dir->
  selector_compare base text rel is_dir false ["*.txt";"!a*";"a.txt"] ["src/**"] ["*";"*.c"] ["*.tmp"])
  [false;true])["";"a";"a.txt";"A.TXT";"src/a";"src/a.txt";"src/nested/a";"/a";"a/";"//"])
 ignore_texts)["";"src";"src/nested";"/"];
 let alphabet=[' ';'\\';'!';'#';'/';'a';'\r';'\n']in
 let rec ignores depth text=selector_compare "base" text "base/a" false true ["**/a";"!/a"] [] [] [];
  if depth>0 then List.iter(fun c->ignores(depth-1)(text^String.make 1 c))alphabet in ignores 4 "";
 List.iter(fun rules->List.iter(fun rel->for fault=0 to 20 do
  selector_compare ~fault "" "a\n/a/**\n!a\n"rel false false rules ["*.C"] ["*"] ["*.tmp"] done)
  ["a";"src/a";"src/a.txt";"A.C";"/a"])
 [ [];["a"];["!a"];["/a";"!/a";"a"];["**/a";"!src/*";"src/a"];["[a]"];["!"] ];
 let long_rule=Search_select.parse_ignore "" ("a"^String.make 1048576 ' ')in
 incr checked;if List.map(fun r->r.Search_select.pat)long_rule<>["a"]then fail "large ignore trailing spaces";
 O.fault_after:=None;
 if O.grep_spec<>N.grep_spec || O.rg_spec<>N.rg_spec || O.rg_types<>N.rg_types then fail "declared option/type tables";
 let option_keys=["e";"f";"r";"R";"H";"h";"E";"F";"G";"P";"i";"no-ignore-case";"s";"S";"no-fixed-strings";"w";"x";"c";"count-matches";"include-zero";"l";"L";"files-without-match";"o";"q";"n";"N";"column";"no-column";"heading";"no-heading";"vimgrep";"p";"Z";"0";"r";"passthru";"a";"binary";"I";"binary-files";"u";"hidden";"no-hidden";"no-ignore";"A";"B";"C";"m"]in
 let option_values=[None;Some "";Some "-1";Some "0";Some "2";Some " 3 ";Some "text";Some "without-match";Some "99999999999999999999999";Some(string_of_int min_int);Some(string_of_int max_int)]in
 List.iter(fun key->List.iter(fun value->option_compare[key,value])option_values)option_keys;
 let random=Random.State.make[|0x0f710;0x2026|]in
 for _=1 to 5000 do
  let opts=List.init(Random.State.int random 40)(fun _->List.nth option_keys(Random.State.int random(List.length option_keys)),List.nth option_values(Random.State.int random(List.length option_values)))in option_compare opts
 done;
 for fault=0 to 5 do option_compare ~fault ["C",Some "2";"B",Some "-1";"A",Some "3";"m",Some "9"]done;
 let specifications=["";":";"py:*.pyw";"custom:*.x";"py:*.new";"custom:more:colons";"not a spec";"!x:!*.x"]in
 List.iter(fun specs->let old=O.added_types specs and fresh=Search_options.added_types specs in
  incr checked;if old<>fresh then fail "type-add precedence";
  let old_listing=String.concat ""(List.map(fun(n,gs)->n^": "^String.concat ", "gs^"\n")(List.sort Stdlib.compare old))in
  if old_listing<>Search_options.listing_types(List.sort Stdlib.compare)fresh then fail "type-list formatting";
  List.iter(fun names->incr checked;
   if O.type_globs old names<>Search_options.type_globs fresh names then fail "type glob order";
   let missing=List.filter(fun name->not(List.mem_assoc name old))names in
   let unknown=match missing with first::_->Some first|[]->None in
   if unknown<>Search_options.unknown_type fresh names then fail "unknown type selection")
   [[];["py"];["unknown";"py"];["custom";"py";"custom"];["";"!x"]])
   [[];specifications;List.rev specifications;["a:one";"a:two";"a:three"]];
 List.iter(fun files->incr checked;
  let old=List.concat files in let fresh=Search_options.flatten_pattern_files(List.rev files)in
  if old<>fresh then fail "linear pattern file order") [[];[[]];[["a"]];[["a";"b"];[];["c";"d"]]];
 checked := !checked + Search_command_checks.run ();
 Printf.printf "search: %d policy/command result, state, effect and fault comparisons passed\n%!" !checked

let () =
 let raw,_ = S.commands Regex.Bre Regex.Ere Regex.Rust in
 let frozen=A.intrinsics in
 let aliases (ops:P.native_intrinsics) =
  ops.native_literal==Re.str,ops.native_alternative==Re.alt,
  ops.native_compile==Re.compile,ops.native_longest==Re.longest in
 if aliases raw<>aliases frozen then fail "native regex primitive aliases changed";
 let group=Re.exec (Re.compile (Re.str "hit")) "hit" in
 let assert_identity ops =
  let first=ops.P.native_group group 99 in
  let second=ops.native_group group 100 in
  first="", first==second, first=="" in
 if assert_identity raw<>assert_identity frozen then fail "missing group empty-string aliases changed";
 let build_native={raw with P.native_exec=(fun pos _ _->if pos=0 then Some group else None)} in
 let build=S.build_with build_native ~syntax:Regex.Ere ~fixed:true ~icase:false ~word:false ~line:false ~smart:false in
 (match build ["hit"] with
  |Ok (matcher:N.matcher)->(match matcher.groups "hit" with
    |[actual] when actual==group->()
    |_->fail "matcher copied or dropped the borrowed capture")
  |Error message->fail message);
 let raised=Failure(Bytes.to_string(Bytes.of_string"regex engine failed")) in
 let with_fault={raw with P.native_exec=(fun _ _ _->raise raised)} in
 (match S.build_with with_fault ~syntax:Regex.Ere ~fixed:true ~icase:false ~word:false ~line:false ~smart:false ["hit"] with
  |Ok (matcher:N.matcher)->(match matcher.groups "hit" with
    |exception error when error==raised->()
    |_->fail "strict match loop changed the raw engine fault identity")
  |Error message->fail message);
 print_endline "PASS: frozen Re primitive, empty capture and borrowed handle identities, plus exact engine faults"

let () =
 let probe make run =
  let owner=Weak.create 1 and text_owner=Weak.create 1 and trace=ref [] in
  let group=Re.exec (Re.compile (Re.str "hit")) "hit" in
  let mark stage =
   Gc.full_major();
   trace:=(stage,Weak.check owner 0,Weak.check text_owner 0):: !trace in
  let offsets groups=mark "offsets";Re.Group.offset groups 0 in
  let bytes text start count=mark "slice";String.sub text start count in
  let native={A.intrinsics with P.native_offsets=offsets;native_substring=bytes}in
  let invoke () =
   let matcher=make (fun _->mark "groups";[group]) in
   let text=Bytes.to_string(Bytes.of_string "hit")in
   Weak.set owner 0 (Some matcher);
   Weak.set text_owner 0 (Some text);
   run native matcher text in
  let outcome=invoke () in
  mark "complete";
  outcome,List.rev !trace in
 let check old fresh =
 if old<>fresh then begin
  let print which (_,stages)=List.iter(fun(stage,matcher,text)->
   Printf.eprintf "%s %s matcher=%b text=%b\n" which stage matcher text)stages in
  print "frozen" old;print "Source" fresh;
  fail "strict matcher callback lifetime changed"
 end in
 let legacy groups={A.test=(fun _->false);groups}
 and current groups={N.test=(fun _->false);groups}in
 check (probe legacy (fun native matcher text->A.replace_with native matcher "$0" text))
   (probe current (fun native matcher text->S.replace_with native matcher "$0" text));
 check (probe legacy (fun _ matcher text->A.spans matcher text))
   (probe current (fun _ matcher text->N.spans matcher text));
 print_endline "PASS: exact frozen matcher and input Weak scopes through span and replacement callbacks"

let () =
 let pattern=Bytes.to_string(Bytes.of_string "borrowed pattern") in
 let original_path=Bytes.to_string(Bytes.of_string "sample/path") in
 let scope=Lwt.new_key() in
 let marker=Failure(Bytes.to_string(Bytes.of_string "injected native selection error")) in
 let probe run throwing =
  let events=ref [] in
  let basename path=
   if path!=original_path then fail "platform basename input lost borrowed path";
   events:=("basename",Lwt.get scope)::!events;
   path in
  let glob ?slash ?icase value path=
   if slash<>Some false || icase<>Some false || value!=pattern || path!=original_path then
    fail "glob callback lost labels or original pattern/path";
   events:=("glob",Lwt.get scope)::!events;
   if throwing then raise marker else true in
  let rule:Search_select.rule={pat=pattern;neg=false;dir_only=false;anchored=false;base=""} in
  let select=run glob basename [rule] ~rel:original_path in
  if !events<>[] then fail "partially applied ignore verdict invoked providers early";
  let result=try Lwt.with_value scope (Some "selector") (fun()->`Result(select ~is_dir:false))
   with exact when exact==marker->`Exact_exception in
  result,List.rev !events in
 let reference (glob : ?slash:bool -> ?icase:bool -> string -> string -> bool) basename =
  Search_select_adapter.ignore_verdict_with
   {Search_select.native_glob=(fun slash icase pat path->glob ~slash ~icase pat path);native_basename=basename} in
 List.iter(fun throwing->
  let expected=probe reference throwing in
  if expected<>probe Search_select_native.with_providers throwing then
   fail "native ignore selection changed labelled timing, provider scope or exception identity"
 )[false;true];
 Printf.printf "PASS: public selector labels, raw callback argument identity, invocation scope and exact exceptions.\n"

let () =
 let module P=Search_output in
 let marker=Failure(Bytes.to_string(Bytes.of_string "native Search output fault")) in
 let line=Bytes.to_string(Bytes.of_string "borrowed line") in
 let label=Bytes.to_string(Bytes.of_string "borrowed filename") in
 let scope=Lwt.new_key() in
 let options:P.output_options={
  o_invert=false;o_count=false;o_count_zero=true;o_count_matches=false;
  o_files_with=false;o_files_without=false;o_max_count=None;o_only=false;o_quiet=false;
  o_line_number=false;o_column=false;o_vimgrep=false;o_after=0;o_before=0;
  o_null=false;o_heading=true;o_replace=None;o_passthru=false} in
 let native_output (test:string->bool) count : unit P.output_intrinsics={
  output_test=test;output_groups=(fun _->[]);output_spans=(fun _->[]);
  output_expand=(fun _ _->assert false);output_replace=(fun _ _->assert false);
  output_offsets=(fun _->assert false);output_substring=String.sub;
  output_format=string_of_int;output_word=Fun.id;output_line=(fun _->line);
  output_line_count=count;output_with_name=(fun()->false)} in
 let original out get set native options label=Search_output_adapter.run ~out ~get ~set native options label in
 let generated out get set native options label=P.run Buffer.add_string out get set native options label in
 let run engine mode fault =
  let events=ref [] in
  let state=ref false in
  let pending,wake=Lwt.task() in
  let emitted=ref None in
  let event tag=
   events:=(tag,Lwt.get scope)::!events;
   if fault=tag then raise marker in
  let out text=
   event "write";
   let response=if fault="rejected" then Lwt.fail marker else pending in
   emitted:=Some(text,response);
   response in
  let get _=event "get";!state in
  let set field value=event (match field with P.Selected->"selected"|P.First_file->"first_file"|P.Printed_group->"printed_group");state:=value in
  let native=native_output (fun text->
   if text!=line then fail "Search matcher did not borrow input line";
   event "match";true) 1 in
  let opts={options with P.o_quiet=mode=0;o_count=mode=1} in
  let result=try Some(Lwt.with_value scope (Some "output") (fun()->engine out get set native opts label))
   with error when error==marker->None in
  let inspect ()=match result with
   | None->`Exact_throw
   | Some p->match Lwt.state p with
    | Lwt.Return()->`Done|Lwt.Sleep->`Pending
    | Lwt.Fail e when e==marker->`Exact_rejection
    | Lwt.Fail Lwt.Canceled->`Cancelled
    | Lwt.Fail e->raise e in
  let initial=inspect() in
  let output=match result,!emitted with
    | Some p,Some(text,raw) -> Some(text,p==raw,text==line,text==label)
    | _ -> None in
  (match fault with
   | "cancel" -> Option.iter Lwt.cancel result
   | _ -> if Lwt.is_sleeping pending then Lwt.wakeup wake());
  initial,inspect(),output,!state,List.rev !events in
 for mode=0 to 2 do
  List.iter(fun fault->
   let expected=run original mode fault in
   if expected<>run generated mode fault then fail "Search changed output promise identity, callback phase or fault prefix"
  )["";"match";"get";"selected";"first_file";"printed_group";"write";"rejected";"cancel"]
 done;
 let observe_release engine cancel =
  let weak_matcher=Weak.create 1 and weak_state=Weak.create 1 in
  let pending,wake=Lwt.task() in
  let trace=ref [] in
  let observe tag=
   Gc.full_major();
   trace:=(tag,Weak.check weak_matcher 0,Weak.check weak_state 0)::!trace in
  let enter ()=
   let matcher_owner=Bytes.make (1024*1024) 'm' in
   let state_owner=Bytes.make (1024*1024) 's' in
   Weak.set weak_matcher 0 (Some matcher_owner);
   Weak.set weak_state 0 (Some state_owner);
   let test _=Bytes.length(Sys.opaque_identity matcher_owner)>0 in
   let get _=Bytes.length(Sys.opaque_identity state_owner)>0 in
   let set _ _=ignore(Sys.opaque_identity state_owner) in
   let out _=observe "write";pending in
   engine out get set (native_output test 1) options label in
  let result=enter() in
  assert (result==pending);
  observe "pending";
  if cancel then Lwt.cancel result else Lwt.wakeup wake();
  observe "complete";
  List.rev !trace in
 List.iter(fun cancel->
  if observe_release original cancel<>observe_release generated cancel then
   fail "Search output changed consumed matcher/state Weak lifetimes"
 )[false;true];
 let quiet=Sys.opaque_identity {options with P.o_quiet=true} in
 let native=native_output (fun _->false) 200_000 in
 let measure engine=
  Gc.full_major();
  let before=Gc.allocated_bytes() in
  let unexpected _=fail "quiet non-matches invoked a state or output provider" in
  let p=engine unexpected unexpected (fun _ _->unexpected ()) native quiet label in
  if p!=Lwt.return_unit then fail "quiet completion did not reuse the native unit promise";
  Gc.allocated_bytes()-.before in
 let old=measure original in
 let current=measure generated in
 if current>old+.8192. then fail "Search quiet loop introduced allocation proportional to the number of lines";
 Printf.printf "PASS: raw Search output phases, exact exceptions, promise identity, Weak lifetimes and 200,000-line allocation (frozen %.0f/generated %.0f B).\n" old current

let () =
 let primitive = Search.primitives in
 assert (primitive.getopt == Cmd.getopt && primitive.int_value == Cmd.int_value &&
         primitive.build_matcher == Search.build && primitive.glob == Glob.matches);
 let replacement = Some (Bytes.to_string (Bytes.of_string "$1")) in
 let maximum = Some max_int in
 let options : Search.opts =
  {invert=true; count=false; count_zero=true; count_matches=false; files_with=true;
   files_without=false; max_count=maximum; only=true; quiet=false; with_name=false;
   line_number=true; column=false; vimgrep=true; after=(-1); before=min_int;
   null=true; heading=false; replace=replacement; passthru=true;
   binary_text=false; binary_skip=false; binary_quiet=false} in
 let frozen (o : Search.opts) : Search_output.output_options =
  {o_invert=o.invert; o_count=o.count; o_count_zero=o.count_zero; o_count_matches=o.count_matches;
   o_files_with=o.files_with; o_files_without=o.files_without; o_max_count=o.max_count;
   o_only=o.only; o_quiet=o.quiet; o_line_number=o.line_number; o_column=o.column; o_vimgrep=o.vimgrep;
   o_after=o.after; o_before=o.before; o_null=o.null; o_heading=o.heading; o_replace=o.replace; o_passthru=o.passthru} in
 let checked = Search_root_runtime.read_output_options in
 let actual = checked options in
 assert (actual = frozen options && actual.o_replace == replacement && actual.o_max_count == maximum);
 let allocation read =
  Gc.full_major ();
  let before = Gc.allocated_bytes () in
  for _ = 1 to 100_000 do ignore (Sys.opaque_identity (read options)) done;
  Gc.allocated_bytes () -. before in
 let expected = allocation frozen and actual = allocation checked in
 assert (actual <= expected +. 4096.);
 Printf.printf "PASS: production Search providers and output option aliases (%.0f/%.0f bytes).\n" expected actual

let () =
  let module Frozen = Ocaml_search_production_reference in
  assert (Search.rg_types == Frozen.rg_types);
  assert (Search.grep_spec == Frozen.grep_spec && Search.rg_spec == Frozen.rg_spec);
  let groups _ = [] and test _ = false in
  let x : Search.matcher = { test; groups } in
  let y : Frozen.matcher = x in
  assert (x == y && x.test == test && y.groups == groups);
  assert (Search.parse_ignore == Frozen.parse_ignore && Search.ignore_verdict == Frozen.ignore_verdict);
  print_endline "PASS: the public Search root exposes the original nominal matcher and table/selector aliases."
