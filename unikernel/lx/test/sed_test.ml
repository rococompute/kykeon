module N = Sed
module O = Ocaml_sed_reference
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
  let fresh = observe (fun () -> Sed_adapter.substitute_with native re (List.map convert_piece parts) ~global ~nth text) in
  if expected_trace <> !trace then fail "substitution ordered primitive trace";
  if old <> fresh then fail (Printf.sprintf "substitution text=%S nth=%d global=%b" text nth global)
let rec old_state = function [] -> [] | i :: rest ->
  (i.O.active, i.O.range_end) :: (match i.O.cmd with O.Block b -> old_state b | _ -> []) @ old_state rest
let rec new_state = function [] -> [] | i :: rest ->
  (i.N.active, i.N.range_end) :: (match i.N.cmd with N.Block b -> new_state b | _ -> []) @ new_state rest
let run_script ?(reuse=2) ?fault script text quiet sep =
  let old = observe (fun () -> O.parse ~ere:true script) in
  let fresh = observe (fun () -> N.parse ~ere:true script) in
  match old, fresh with
  | Error a, Error b when a = b -> incr checked
  | Ok old, Ok fresh ->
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
      let substitute = Sed_adapter.substitute_with native in
      let n = observe (fun () -> let r = N.execute_with ~regex_matches ~substitute fresh ~quiet ~sep ~read_file:(read reads_new) ~filename:"fixture" (N.split_input ~sep text) in r.N.output,r.status,r.writes) in
      incr checked;
      if !(O.primitive_trace) <> !trace then fail ("execution ordered regex/group trace " ^ script);
      if o <> n || !reads_old <> !reads_new || old_state old <> new_state fresh then
        fail (Printf.sprintf "execution script=%S text=%S quiet=%b" script text quiet)
    done
  | _ -> fail ("parser mismatch " ^ script)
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
  let fresh=observe(fun()->Sed_adapter.substitute_with native re (List.map convert_piece parts) ~global:true ~nth:1 "aa bb") in
  incr checked;
  if old<>fresh || expected_trace<> !trace then fail ("substitution fault prefix " ^ string_of_int fault)
 done;
 O.fault_after:=None
let () =
 check_faults ();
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
 O.fault_after := None;
 let big=String.make 200000 'a' in
 check_sub (compile true "a") [O.Lit "xyz"] true 1 big;
 check_sub (compile true "a*") [O.Case 'U';O.Group 0] true 1 (String.make 1048576 'a');
 List.iter (fun width -> let text=String.init 256 Char.chr in
   incr checked; if O.visual text width <> N.visual text width then fail "all-byte visual") [min_int;-1;0;1;2;3;4;70;max_int];
 Printf.printf "sed: %d replacement/execution/state comparisons passed\n%!" !checked
