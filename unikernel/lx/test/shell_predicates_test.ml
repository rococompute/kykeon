module O = Ocaml_shell_predicates_reference
module P = Shell_predicates
let checked = ref 0
let fault = ref None
let events = ref []
let fault_exception = ref (fun () -> Failure "injected predicate fault")
let log event = events := event :: !events; match !fault with
 | Some 0 -> raise (!fault_exception ()) | Some n -> fault := Some (n-1) | None -> ()
let native = {Shell_predicates_native.expr_native with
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
 let actual=observe(fun()->Shell_predicates.expr_eval_with native args) in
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

let predicate_checked = ref 0
let make_io () = Shell.make_io ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit)
 ~cwd:"/" ~env:["x","3";"BASH_REMATCH","old";"BASH_REMATCH[0]","old0";"BASH_REMATCH_EXTRA","oldextra";"KEEP","yes"]
 ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none) ()
let test_native native = {native with P.expression_native={native.P.expression_native with
  P.integer_parse=(fun text->log("parse:"^text);int_of_string_opt text)}}
let test_effects io effects = {effects with
 Shell_predicates.lookup=(fun follow path->log("lookup:"^string_of_bool follow^":"^io.Shell.state.Shell.State.state_cwd^":"^path);effects.Shell_predicates.lookup follow path);
 variable=(fun name->log("get:"^name);effects.variable name);
 arithmetic=(fun text->log("arith:"^text);effects.arithmetic text);
 compile=(fun text->log("compile:"^text);effects.compile text);
 execute=(fun regex text->log("execute:"^text);effects.execute regex text);
 group=(fun groups number->log("group:"^string_of_int number);effects.group groups number);
 set=(fun name text->log("set:"^name^":"^text);effects.set name text);
}
let check_predicate ?fails dbl args =
 incr predicate_checked;
 let old_io=make_io () and new_io=make_io () in
 O.events:=[];O.remaining:=fails;
 let expected=observe(fun()->O.test_eval old_io ~dbl args) in
 events:=[];fault:=fails;
 let actual=observe(fun()->Shell.test_eval_with ~native_map:test_native ~effects_map:(test_effects new_io) new_io ~dbl args) in
 if expected<>actual || !(O.events)<> !events || old_io.Shell.state<>new_io.Shell.state then
   failwith (Printf.sprintf "predicate mismatch dbl=%b args=[%s] old=%s new=%s traceold=[%s] tracenew=[%s]"
    dbl (String.concat ";" (List.map (fun(a,b)->Printf.sprintf "(%S,%S)" a b) args))
    (Marshal.to_string expected [] |> String.escaped) (Marshal.to_string actual [] |> String.escaped)
    (String.concat ";" (List.rev !(O.events))) (String.concat ";" (List.rev !events)))
let () =
 let root=Vfs.root in root.kind<-Vfs.Dir(Hashtbl.create 16);
 let file=Vfs.new_file "abc" in file.mode<-0o755; file.mtime<-3.;
 let empty=Vfs.new_file "" in empty.mode<-0o644;empty.mtime<-1.;
 Vfs.add root "file" file;Vfs.add root "alias" file;Vfs.add root "empty" empty;
 Vfs.add root "dir" (Vfs.mk (Vfs.Dir (Hashtbl.create 1)) 0o755);
 Vfs.add root "builtin" (Vfs.mk (Vfs.Builtin "echo") 0o644);
 Vfs.add root "link" (Vfs.mk (Vfs.Symlink "/file") 0o777);
 Vfs.add root "dangling" (Vfs.mk (Vfs.Symlink "/missing") 0o777);
 Vfs.add root "char" (Vfs.mk (Vfs.Chr "null") 0o666);
 List.iter (fun (name,time)->let node=Vfs.new_file "" in node.mtime<-time;Vfs.add root name node) ["nan",nan;"inf",infinity;"minus-inf",neg_infinity];
 let alphabet=["";"x";"0";"1";"!";"(";")";"-n";"-z";"-v";"-o";"-a";"-eq";"=";"=~";"&&";"||";"file";"missing";"errexit"] in
 List.iter(fun dbl->
  let rec sequences n reversed = check_predicate dbl (List.rev reversed); if n>0 then List.iter(fun t->sequences(n-1)((t,t)::reversed))alphabet in
  sequences 3 [];
  List.iter(fun op->List.iter(fun path->check_predicate dbl [op,op;path,path]) ["file";"alias";"empty";"dir";"builtin";"link";"dangling";"char";"missing";""])
   ["-e";"-a";"-f";"-d";"-s";"-r";"-w";"-x";"-L";"-h";"-n";"-z";"-b";"-c";"-p";"-S";"-t";"-g";"-u";"-k";"-O";"-G";"-N";"-v";"-o"];
  List.iter(fun op->List.iter(fun a->List.iter(fun b->check_predicate dbl [a,a;op,op;b,b]) ["file";"alias";"empty";"missing";"dir";"nan";"inf";"minus-inf"]) ["file";"alias";"empty";"missing";"dir";"nan";"inf";"minus-inf"])["-nt";"-ot";"-ef"];
  List.iter(fun args->let pairs=List.map(fun x->x,x)args in check_predicate dbl pairs;for n=0 to 12 do check_predicate ~fails:n dbl pairs done)
   [["x+=1";"-eq";"x+=1"];["1";"-eq";"bad"];["bad";"-eq";"1"];["";"-a";"x+=1";"-gt";"0"];
    ["1";"-o";"x+=1";"-gt";"0"];["(";"file";"-ef";"alias";")";"-a";"-v";"x"];
    ["file";"-nt";"empty"];["ab";"=~";"(a)(b)?"];["b";"=~";"(a)?b"];["a";"=~";"["];
    ["a";"=~";"nomatch"];["file";"-ef";"alias"];
    ["a";"&&";"b";"=~";"(b)"];["";"&&";"x+=1";"-gt";"0"];["1";"||";"x+=1";"-gt";"0"]];
  let random=Random.State.make [|1979;42|] in
  for _=1 to 5000 do check_predicate dbl (List.init (Random.State.int random 15) (fun _->let t=List.nth alphabet (Random.State.int random (List.length alphabet)) in t,t)) done
 ) [false;true];
 List.iter(fun pattern->check_predicate true ["abc","ignored";"=","=";"not abc",pattern]) ["a*";"a\\*";"[ab]bc";"?"];
 for byte=0 to 255 do let text=String.make 1(Char.chr byte)^"1"^String.make 1(Char.chr byte) in
   check [text;"+";"1"];check_predicate false [text,text;"-eq","-eq";"1","1"] done;
 Printf.printf "shell predicates: %d test/[[ values/errors/states/ordered primitive traces passed\n%!" !predicate_checked

let () =
 check_predicate false ["-n","-n";String.make 1048576 'a',""];
 check_predicate false (List.init 10000 (fun _->"!","!") @ ["x","x"]);
 let eager_terms=List.concat (List.init 1000 (fun _->["x+=1","x+=1";"-gt","-gt";"0","0";"&&","&&"])) in
 check_predicate true (eager_terms @ ["-v","-v";"x","x"]);
 List.iter(fun make_exception ->
   O.fault_exception:=make_exception;fault_exception:=make_exception;
   List.iter(fun args->for n=0 to 18 do check ~fails:n args done)
    [["1";"+";"2"];["1";"=";"2"];["a";":";"\\(a\\)"];["aa";":";"a*"];["substr";"abc";"1";"2"]];
   List.iter(fun dbl->List.iter(fun args->let pairs=List.map(fun s->s,s)args in
     for n=0 to 18 do check_predicate ~fails:n dbl pairs done)
     [["x+=1";"-eq";"x+=1"];["file";"-nt";"empty"];["ab";"=~";"(a)(b)"];["b";"=~";"(a)?b"];["-v";"x"]]) [false;true]
 ) [(fun()->Failure "injected predicate fault");(fun()->Invalid_argument "injected predicate fault");(fun()->Not_found)];
 Printf.printf "shell predicates total: %d expr and %d test/[[ comparisons passed\n%!" !checked !predicate_checked

let () =
 let payload = Bytes.to_string (Bytes.make 117 'e') in
 let marker = Invalid_argument "no expression recovery" in
 let observe engine provider =
  let intrinsic = {native with P.integer_parse=provider} in
  try match engine intrinsic ["1";"+";"2"] with
  | Error text -> `Text (text == payload)
  | Ok _ -> `Unexpected
  with error -> `Exception (error == marker)
 in
 let frozen = Shell_predicates_adapter.expr_eval_with and source = P.expr_eval_with in
 let failure _ = raise (Failure payload) and foreign _ = raise marker in
 if observe frozen failure <> `Text true || observe source failure <> `Text true ||
    observe frozen foreign <> `Exception true || observe source foreign <> `Exception true then
  failwith "predicate driver changed the native exception boundary";
 print_endline "PASS: exact frozen predicate Failure message and foreign exception identities."
