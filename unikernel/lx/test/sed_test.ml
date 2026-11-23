module N = Sed
module O = Ocaml_sed_reference
let generated_substitute native re parts ~global ~nth text = Sed_policy.substitute_with native re parts global nth text
let checked = ref 0
let fail message = failwith ("sed differential: " ^ message)
let error_message = function
  | N.Sed_error s | O.Sed_error s -> "Sed_error:" ^ s
  | e -> Printexc.to_string e
let observe f = try Ok (f ()) with e -> Error (error_message e)
let compile ere source = match Regex.compile (if ere then Regex.Ere else Regex.Bre) source with Ok r -> r | Error e -> fail e
let rec convert_piece = function O.Lit s -> N.Lit s | O.Group k -> N.Group k | O.Case c -> N.Case c
let check_sub re parts global nth text =
  incr checked;
  O.primitive_trace := []; O.fault_after := None;
  let old = observe (fun () -> O.substitute re parts ~global ~nth text) in
  let expected_trace = !(O.primitive_trace) in
  let trace = ref [] in
  let log s = trace := s :: !trace in
  let native = {Sed_adapter.intrinsics with
    Sed_policy.regex_exec = (fun pos re text -> log ("exec:" ^ string_of_int pos); Regex.exec ~pos re text);
    group_offset = (fun g -> log "offset:0"; Re.Group.offset g 0);
    group_text = (fun g k -> log ("group:" ^ string_of_int k); Sed_adapter.group_text g k)} in
  let fresh = observe (fun () -> generated_substitute native re (List.map convert_piece parts) ~global ~nth text) in
  if expected_trace <> !trace then fail "substitution ordered primitive trace";
  if old <> fresh then fail (Printf.sprintf "substitution text=%S nth=%d global=%b" text nth global)
let rec old_state = function [] -> [] | i :: rest ->
  (i.O.active, i.O.range_end) :: (match i.O.cmd with O.Block b -> old_state b | _ -> []) @ old_state rest
let rec new_state = function [] -> [] | i :: rest ->
  (i.N.active, i.N.range_end) :: (match i.N.cmd with N.Block b -> new_state b | _ -> []) @ new_state rest
let regex_shape = function
 | None -> "previous"
 | Some regex -> Marshal.to_string (regex.Regex.groups, List.map (fun text ->
     match Regex.exec regex text with None -> None | Some groups ->
       Some (List.init (regex.groups + 1) (fun k -> observe (fun () -> Re.Group.offset groups k,Re.Group.get groups k))))
     ["";"a";"b";"ab";"a\nb";"[]^";"a/a";"A";"\000\255"]) []
let old_address = function
 | O.Line k -> "line" ^ string_of_int k | O.Last -> "last" | O.Re r -> "regex" ^ regex_shape r
 | O.Step(a,b) -> Printf.sprintf "step:%d:%d" a b | O.Zero -> "zero"
let old_second = function O.A a -> "a" ^ old_address a | O.Plus k -> "+" ^ string_of_int k | O.Mult k -> "~" ^ string_of_int k
let old_piece = function O.Lit s -> "lit" ^ s | O.Group k -> "group" ^ string_of_int k | O.Case c -> "case" ^ String.make 1 c
let rec old_shape ins = Marshal.to_string (Option.map old_address ins.O.a1,Option.map old_second ins.O.a2,ins.O.neg,old_command ins.O.cmd) []
and old_command = function
 | O.Block body -> "block" ^ Marshal.to_string (List.map old_shape body) []
 | O.Subst s -> "subst" ^ Marshal.to_string (regex_shape s.re,List.map old_piece s.repl,s.global,s.nth,s.print,s.wfile) []
 | O.Trans(a,b) -> "trans" ^ Marshal.to_string (a,b) [] | O.Text(c,t) -> "text" ^ Marshal.to_string(c,t) []
 | O.Simple c -> "simple" ^ String.make 1 c | O.Quit(p,c) -> "quit" ^ Marshal.to_string(p,c) []
 | O.Label l -> "label" ^ l | O.Branch(k,l) -> "branch" ^ Marshal.to_string(k,l) []
 | O.ReadFile f -> "read" ^ f | O.WriteFile f -> "write" ^ f
let new_address = function
 | N.Line k -> "line" ^ string_of_int k | N.Last -> "last" | N.Re r -> "regex" ^ regex_shape r
 | N.Step(a,b) -> Printf.sprintf "step:%d:%d" a b | N.Zero -> "zero"
let new_second = function N.A a -> "a" ^ new_address a | N.Plus k -> "+" ^ string_of_int k | N.Mult k -> "~" ^ string_of_int k
let new_piece = function N.Lit s -> "lit" ^ s | N.Group k -> "group" ^ string_of_int k | N.Case c -> "case" ^ String.make 1 c
let rec new_shape ins = Marshal.to_string (Option.map new_address ins.N.a1,Option.map new_second ins.N.a2,ins.N.neg,new_command ins.N.cmd) []
and new_command = function
 | N.Block body -> "block" ^ Marshal.to_string (List.map new_shape body) []
 | N.Subst s -> "subst" ^ Marshal.to_string (regex_shape s.re,List.map new_piece s.repl,s.global,s.nth,s.print,s.wfile) []
 | N.Trans(a,b) -> "trans" ^ Marshal.to_string (a,b) [] | N.Text(c,t) -> "text" ^ Marshal.to_string(c,t) []
 | N.Simple c -> "simple" ^ String.make 1 c | N.Quit(p,c) -> "quit" ^ Marshal.to_string(p,c) []
 | N.Label l -> "label" ^ l | N.Branch(k,l) -> "branch" ^ Marshal.to_string(k,l) []
 | N.ReadFile f -> "read" ^ f | N.WriteFile f -> "write" ^ f
let run_script ?(reuse=2) ?(ere=true) ?fault ?parser_fault script text quiet sep =
  O.primitive_trace := []; O.fault_after := parser_fault;
  let old = observe (fun () -> O.parse ~ere script) in
  let old_parse_trace = !(O.primitive_trace) in
  let trace = ref [] and remaining = ref parser_fault in
  let log event = trace := event :: !trace;
    match !remaining with Some 0 -> failwith "injected sed primitive fault" | Some n -> remaining := Some (n-1) | None -> () in
  let native = {Sed_policy.parse_native_integer=(fun source->log ("integer:" ^ source);int_of_string source);
    parse_native_regex=(fun ere icase source->log (Printf.sprintf "compile:%b:%s:%s" icase (if ere then "ere" else "bre") source);
      Sed_adapter.parser_intrinsics.Sed_policy.parse_native_regex ere icase source);
    parse_native_unescape=(fun source->log ("unescape:" ^ source);Stubs.unescape source);
    parse_native_trim=(fun source->log ("trim:" ^ source);String.trim source)} in
  let fresh = observe (fun () -> N.parse_with native ~ere script) in
  if old_parse_trace <> !trace then fail ("parser ordered native primitive trace " ^ script);
  match old, fresh with
  | Error a, Error b when a = b -> incr checked
  | Ok old, Ok fresh ->
    if List.map old_shape old <> List.map new_shape fresh then fail ("parse tree " ^ script);
    let flat_old=Array.map (function O.I ins -> "I" ^ old_shape ins | O.Open(ins,t)->"Open" ^ string_of_int !t ^ old_shape ins | O.Close -> "Close") (O.flatten old) in
    let flat_new=Array.map (function N.I ins -> "I" ^ new_shape ins | N.Open(ins,t)->"Open" ^ string_of_int !t ^ new_shape ins | N.Close -> "Close") (N.flatten fresh) in
    if flat_old<>flat_new then fail ("flattened program " ^ script);
    for _ = 1 to reuse do
      let reads_old = ref [] and reads_new = ref [] in
      let read trace file = trace := !trace @ [file]; if file = "missing" then None else Some ("[" ^ file ^ "]") in
      O.primitive_trace := []; O.fault_after := fault;
      let o = observe (fun () -> let r = O.execute old ~quiet ~sep ~read_file:(read reads_old) ~filename:"fixture" (O.split_input ~sep text) in r.O.output,r.status,r.writes) in
      let trace = ref [] and remaining = ref fault in
      let log event =
        trace := event :: !trace;
        match !remaining with Some 0 -> failwith "injected sed primitive fault" | Some n -> remaining := Some (n-1) | None -> () in
      let native = {Sed_adapter.intrinsics with
        Sed_policy.regex_exec=(fun pos re text->log ("exec:" ^ string_of_int pos);Regex.exec ~pos re text);
        group_offset=(fun groups->log "offset:0";Re.Group.offset groups 0);
        group_text=(fun groups number->try log ("group:" ^ string_of_int number);Re.Group.get groups number with _->"")} in
      let regex_matches regex text = log "matches"; Regex.matches regex text in
      let substitute = generated_substitute native in
      let n = observe (fun () -> let r = N.execute_with ~regex_matches ~substitute fresh ~quiet ~sep ~read_file:(read reads_new) ~filename:"fixture" (N.split_input ~sep text) in r.N.output,r.status,r.writes) in
      incr checked;
      if !(O.primitive_trace) <> !trace then fail ("execution ordered regex/group trace " ^ script);
      if o <> n || !reads_old <> !reads_new || old_state old <> new_state fresh then
        fail (Printf.sprintf "execution script=%S text=%S quiet=%b" script text quiet)
    done
  | _ -> fail ("parser mismatch " ^ script)
let parse_only ere script =
  O.primitive_trace := []; O.fault_after := None;
  let old = observe (fun () -> List.map old_shape (O.parse ~ere script)) in
  let fresh = observe (fun () -> List.map new_shape (N.parse ~ere script)) in
  incr checked;
  if old <> fresh then fail ("parser-only tree/error " ^ script)
let check_faults () =
 let re=compile true "(a*)" in
 let parts=[O.Group 0;O.Case 'u';O.Group 1;O.Lit "x"] in
 for fault=0 to 20 do
  O.primitive_trace := []; O.fault_after := Some fault;
  let old=observe(fun()->O.substitute re parts ~global:true ~nth:1 "aa bb") in
  let expected_trace= !(O.primitive_trace) in
  let trace=ref [] and remaining=ref fault in
  let log event=trace:= event :: !trace; if !remaining=0 then failwith "injected sed primitive fault" else decr remaining in
  let native={Sed_adapter.intrinsics with
    Sed_policy.regex_exec=(fun pos re text->log("exec:"^string_of_int pos);Regex.exec ~pos re text);
    group_offset=(fun g->log "offset:0";Re.Group.offset g 0);
    group_text=(fun g k->try log("group:"^string_of_int k); Re.Group.get g k with _->"")} in
  let fresh=observe(fun()->generated_substitute native re (List.map convert_piece parts) ~global:true ~nth:1 "aa bb") in
  incr checked;
  if old<>fresh || expected_trace<> !trace then fail ("substitution fault prefix " ^ string_of_int fault)
 done;
 O.fault_after:=None
let () =
 check_faults ();
 let random=Random.State.make [|0x5ed;0x2026|] in
 for _=1 to 10000 do
   let text=String.init (Random.State.int random 200) (fun _->Char.chr (Random.State.int random 256)) in
   parse_only false text;parse_only true text
 done;
 List.iter (fun script -> parse_only false script;parse_only true script)
 ["}";"{{}}p";"{{p}";"1:label";":";"1,!p";"1,+p";"1,~p";"1~p";
  "4611686018427387903p";"4611686018427387904p";"s/a/x/0g2g3pIIMMw file";
  "s/a/x/gp2e";"s/a/x/w file;still filename";"y/ab/a/";"l 99p";"q 9p";
  ":x;b x;t x;T x";"\\#a\\#b#IMp";"/[]a]/I,/[^]b]/Mp";"a\\\nfirst\\\nsecond\n p"];

 let patterns = [""; "a"; "a*"; "x*"; ".*"; "^"; "$"; "a|b"; "()"; "(a*)(b*)"; "[ab]+"; "[^x]*"; "\\b"; "(.*)(.*)"] in
 let texts = [""; "a"; "b"; "aa"; "ab"; "aba"; "xabcx"; "\n"; "a\nb"; "AbBa"; "\000\255a"; String.make 1000 'a'] in
 let replacements = [[]; [O.Group 0]; [O.Lit "x"]; [O.Group 1;O.Group 2]; [O.Group 9;O.Lit "a"]; [O.Case 'U';O.Group 0;O.Case 'E';O.Lit "x"];
   [O.Case 'u';O.Group 9;O.Lit "aB"]; [O.Case 'L';O.Case 'u';O.Group 0;O.Lit "ABC"]; [O.Case 'U';O.Case 'l';O.Lit "";O.Group 1;O.Group 0]; [O.Case 'x';O.Lit "aB"]] in
 List.iter (fun pat -> let re=compile true pat in List.iter (fun text -> List.iter (fun pieces -> List.iter (fun nth -> List.iter (fun global -> check_sub re pieces global nth text) [false;true]) [-2;0;1;2;4;max_int]) replacements) texts) patterns;
 let commands = [""; "p"; "d"; "D"; "P"; "n;p"; "N;P;D"; "N;D"; "h;G;x;p"; "H;g;p"; "z;="; "l;F"; "q 7"; "Q 9"; "a appended"; "i inserted"; "c changed"; "r file\nr missing\nw result"; "w /dev/stdout";
   "s/a/A/gp"; "s//x/"; "s/a/x/;s//y/g"; "s/(a*)/\\u\\1&/g"; "s/a/x/2g;w result"; "y/ab/AB/";
   "s/a/A/;t yes;d;:yes;p"; "s/a/A/;T no;p;:no;="; "b done;d;:done;p"; "b absent";
   "{p;{s/a/A/g;p};p}"; "1,2{p;d}"; "0,/a/{p;w result}"; "2,+1c changed"; "2,~3c changed"] in
 let addresses=["";"1";"$";"/a/";"//";"0";"0~2";"1~2";"2~0";"1,2";"2,1";"1,$";"0,/a/";"1,/a/";"1,//";"1,+2";"2,~3";"1,~0";"0,3";"0,+1";"0,//"; "1,~4611686018427387903"] in
 let inputs=["";"a";"a\n";"b\na\nb\na\n";"a\nb\nc";"\000a\000b\000";"\na\n\n"] in
 List.iter (fun command -> List.iter (fun text -> List.iter (fun quiet -> List.iter (fun sep -> run_script command text quiet sep) ['\n';'\000']) [false;true]) inputs) commands;
 List.iter (fun address -> List.iter (fun command -> List.iter (fun text -> run_script (address ^ command) text false '\n';run_script (address ^ "!" ^ command) text true '\n') inputs) ["p";"d";"{s/a/A/;p}";"c changed"]) addresses;
 List.iter (fun script -> for fault=0 to 12 do
   run_script ~reuse:2 ~fault script "a\nb\na\n" false '\n'
 done) ["0,/a/p"; "0,//p"; "/a/,/b/{s/(a)/\\U\\1/gp;w result}"; "s/a/A/g;T out;N;s//X/g;:out;p"; "r before\n/a/p\nr after"];
 List.iter (fun script -> for parser_fault=0 to 12 do
   run_script ~reuse:1 ~parser_fault script "a\nb\n" true '\n'
 done) ["1~2,/a/IM{s/a/x/g2I;:label}"; "1,+3s/a/x/2gpw file"; "y/a/\\t/;p"; "s/a/x/eeee"; "b label ;: label "; "2,~3q 9"; "0,//p"; "l 9999999999999999999999999"; "s/a/x/9999999999999999999999999"];
 O.fault_after := None;
 let alphabet=['s';'y';'p';'d';'h';'a';'i';'c';'/';'&';'\\';'[';']';'^';'0';'1';';';'\n';' ';'{';'}';'!'] in
 let rec scripts length prefix =
   run_script ~reuse:1 prefix "a\nb\n" true '\n';
   if length>0 then List.iter (fun c->scripts (length-1) (prefix ^ String.make 1 c)) alphabet in
 scripts 3 "";
 List.iter (fun script -> run_script ~ere:false script "a\nb\na\n" false '\n')
   ["s/\\(a\\)/[\\1]/gp";"s/a\\|b/X/g";"s/\\+a/literal/g";"\\#a#IMp";"0,/a/p";"s#a\\#b#X#g";"s/[a]/\\U&/Ig";"1,~3{p;s/a/A/}"];
 run_script ~reuse:1 ":again;s/x//;t again;p" (String.make 5000 'x' ^ "\n") true '\n';
 for depth=1 to 40 do
   run_script ~reuse:2 (String.make depth '{' ^ "s/a/A/g;p" ^ String.make depth '}') "a\nb\n" true '\n'
 done;
 List.iter (fun delimiter ->
   let d=String.make 1 delimiter in
   List.iter (fun pattern -> List.iter (fun replacement ->
     run_script ~reuse:1 ("s" ^ d ^ pattern ^ d ^ replacement ^ d ^ "gp") "a\nb\n" true '\n')
       ["&";"\\1";"\\U&\\E";"\\u\\9Ab";"a\\nb\\tc";"\\" ^ d;"\\\n"])
     ["a";"[a]";"[]a]";"[^]a]";"a*";"\\" ^ d])
   (List.init 256 Char.chr);
 List.iter (fun kind -> run_script ~reuse:1 (String.make 1 kind ^ " " ^ String.make 1048576 'x') "a\n" true '\n') ['a';'i';'c'];
 let large_replacement=String.make 1048576 'x' in
 run_script ~reuse:1 ("s/a/" ^ large_replacement ^ "/") "a\n" true '\n';
 let big=String.make 200000 'a' in
 check_sub (compile true "a") [O.Lit "xyz"] true 1 big;
 check_sub (compile true "a*") [O.Case 'U';O.Group 0] true 1 (String.make 1048576 'a');
 List.iter (fun width -> let text=String.init 256 Char.chr in
   incr checked; if O.visual text width <> N.visual text width then fail "all-byte visual") [min_int;-1;0;1;2;3;4;70;max_int];
 Printf.printf "sed: %d replacement/execution/state comparisons passed\n%!" !checked
