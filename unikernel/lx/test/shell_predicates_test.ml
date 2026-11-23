module O = Ocaml_shell_predicates_reference
module P = Shell_predicates
let checked = ref 0
let fault = ref None
let events = ref []
let log event = events := event :: !events; match !fault with
 | Some 0 -> failwith "injected predicate fault" | Some n -> fault := Some (n-1) | None -> ()
let native = {Shell_predicates_adapter.expr_native with
 P.integer_parse=(fun text -> log ("parse:" ^ text); int_of_string_opt text);
 regex_compile=(fun text -> log ("compile:" ^ text); match Regex.compile Regex.Bre text with Ok r -> P.Inr r | Error m -> P.Inl m);
 regex_execute=(fun regex text -> log ("execute:" ^ text); Regex.exec regex text);
 regex_offset=(fun group -> log "offset"; Re.Group.offset group 0);
 regex_group=(fun group number -> try log ("group:" ^ string_of_int number); Re.Group.get group number with Not_found -> "");
}
let observe f = try `Value (f ()) with exn -> `Error (Printexc.to_string exn)
let check ?fails args =
 incr checked;
 O.events:=[];O.remaining:=fails;
 let expected=observe(fun()->O.expr_eval args) in
 events:=[];fault:=fails;
 let actual=observe(fun()->Shell_predicates_adapter.expr_eval_with native args) in
 if expected<>actual || !(O.events)<> !events then
   failwith (Printf.sprintf "expr mismatch args=[%s] old=%s new=%s traceold=[%s] tracenew=[%s]"
    (String.concat ";" (List.map (Printf.sprintf "%S") args))
    (Marshal.to_string expected [] |> String.escaped) (Marshal.to_string actual [] |> String.escaped)
    (String.concat ";" (List.rev !(O.events))) (String.concat ";" (List.rev !events)))
let () =
 let alphabet=["";"a";"0";"1";"2";"-1";"length";"substr";"index";"match";"(";")";"+";"-";"*";"/";"%";"|";"&";":";"=";"<";">=";"[";"a*"] in
 let rec sequences n reversed = check (List.rev reversed); if n>0 then List.iter(fun token->sequences(n-1)(token::reversed))alphabet in
 sequences 3 [];
 let numbers=[string_of_int min_int;string_of_int max_int;"-4611686018427387905";"4611686018427387904";"-1";"0";"1";"2";"0x10";"0b11";" 2 ";"bad"] in
 List.iter(fun a->List.iter(fun b->List.iter(fun op->check [a;op;b]) ["+";"-";"*";"/";"%";"=";"!=";"<";">";"<=";">="])numbers)numbers;
 List.iter (fun args -> check args; for fault=0 to 16 do check ~fails:fault args done)
  [["0";"|";"match";"aa";"a*"];["1";"|";"bad";"/";"0"];["(";"1";"+";"2";")";"*";"3"];
   ["substr";"abcdef";"2";"3"];["index";"abcd";"dc"];["length";"substr";"abcdef";"2";"3"];
   ["substr";"a";"bad";"1"];["substr";"abc";"2";"length";"bc"];
   ["a";":";"\\(a\\)"];["aa";":";"a*"];["b";":";"a*"];["a";":";"["]];
 let random=Random.State.make [|1729;42|] in
 for _=1 to 5000 do check (List.init (Random.State.int random 14) (fun _->List.nth alphabet (Random.State.int random (List.length alphabet)))) done;
 let big=String.make 1048576 'a' in check ["length";big]; check ["index";big;"b"];check ["substr";big;"2";"3"];
 check ("1"::List.concat (List.init 10000 (fun _->["+";"1"])));
 Printf.printf "shell predicates: %d expr values/errors/ordered primitive traces passed\n%!" !checked
