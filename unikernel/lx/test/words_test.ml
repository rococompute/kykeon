(* Byte-for-byte differential checks of the word policies used by the shell. *)
module R = Ocaml_words_reference
let checked = ref 0
let check input =
  let compare label expected actual =
    if expected <> actual then failwith (label ^ " differs for " ^ String.escaped input) in
  compare "is_name" (R.is_name input) (Shell.is_name input);
  compare "assign_parts" (R.assign_parts input) (Shell.assign_parts input);
  compare "is_assign" (R.is_assign input) (Shell.is_assign input);
  compare "display" (R.display input) (Shell.display input);
  compare "to_pattern" (R.to_pattern input) (Shell.to_pattern input);
  compare "shell_quote" (R.shell_quote input) (Shell.shell_quote input);
  compare "backslash_quote" (R.backslash_quote input) (Shell.backslash_quote input);
  compare "ansi_c" (R.ansi_c input) (Shell.ansi_c input);
  compare "in_assignment" (R.in_assignment input) (Shell.in_assignment input);
  compare "encode" (R.encode input) (Shell.encode input);
  incr checked
let () =
  List.iter check [""; "name"; "_"; "x9"; "9x"; "a=b"; "a+=b=c"; "+=x";
    "a++=b"; "a.b=c"; "a=hello world"; "x=\000\255"; "a'b"; "a\\b";
    "\003"; "\004"; "\005"; "\003*\004?\005x"; "line\n\t\r\127"; "π"; "🦉"];
  List.iter check ["$name"; "${name:-value}"; "$(echo hi)"; "$((1+2))";
    "'literal $name'"; "\"quoted $name\""; "\"$(echo hi)\""; "`echo hi`";
    "~user/path"; "~+/path"; "a~user"; "*?[a-z]"; "\\*"; "\"\\\n\"";
    "'unterminated"; "\"unterminated"; "$'unterminated\\"; "$'\\x41'" ];
  List.iter check ["\\x"; "\\x00"; "\\xFF"; "\\xfg"; "\\777"; "\\0123";
    "\\q"; "\\"; "\\n\\t\\r\\a\\b\\e\\E\\f\\v\\\\\\'\\\""; "a=:"; "a+=x:"; "1a=:"];
  check (String.init 256 Char.chr);
  for a = 0 to 255 do
    check (String.make 1 (Char.chr a));
    for b = 0 to 255 do check (String.init 2 (function 0 -> Char.chr a | _ -> Char.chr b)) done
  done;
  let rng = Random.State.make [|0x574f5244; 0x534f4d41|] in
  for i = 1 to 10000 do
    let value = String.init (Random.State.int rng 128) (fun _ -> Char.chr (Random.State.int rng 256)) in
    check value;
    if i mod 2 = 0 then check ("variable_" ^ string_of_int i ^ (if i mod 4 = 0 then "+=" else "=") ^ value)
  done;
  (* Exercise linear, stack-safe conversion of large words. *)
  List.iter check [String.make (1024 * 1024) 'a';
                  String.init 65536 (fun i -> Char.chr (i mod 256))];
  Printf.printf "PASS: %d byte strings match OCaml for ten word policies, including all one/two-byte inputs and large words.\n" !checked;
  let tildes = ref 0 in
  let check_tilde src index =
    List.iter (fun assignment ->
      let actual = Shell.tilde_prefix src index ~assignment in
      if actual <> R.tilde_prefix src index ~assignment then
        failwith ("tilde differs for " ^ String.escaped src);
      Option.iter (fun (_, ending) -> assert (index + 1 <= ending && ending <= String.length src)) actual;
      incr tildes) [false; true]
  in
  List.iter (fun raw -> check_tilde ("~" ^ raw) 0; check_tilde ("prefix~" ^ raw) 6)
    [""; "user/path"; "+"; "++"; "-"; ":/"; "a:b"; "a+b/"; "a-b/"; "a.b/";
     "a b"; "0/"; "π"; "🦉"; String.make 65536 'a'];
  let dollars = ref 0 in
  let check_dollar src index =
    List.iter (fun quoted ->
      let capture scan =
        let output = ref [] in
        let mark kind text = output := (`Marker (kind, text)) :: !output in
        let add text = output := (`Literal text) :: !output in
        let result = try Ok (scan src index ~quoted ~mark ~add) with Invalid_argument _ -> Error () in
        result, List.rev !output
      in
      let expected = capture R.scan_dollar and actual = capture Shell.scan_dollar in
      if expected <> actual then failwith ("dollar differs for " ^ String.escaped src);
      (match fst actual with Ok ending -> assert (ending <= String.length src + 1) | Error () -> ());
      incr dollars) [false; true]
  in
  List.iter (fun raw -> check_dollar ("$" ^ raw) 0; check_dollar ("prefix$" ^ raw) 6)
    [""; "((1+2))"; "(("; "(echo hi)"; "(\"nested)\")"; "{x:-${y}}"; "{x";
     "'abc'"; "'"; "'abc\\"; "'\\x41'"; "'a\\'b'"; "?"; "@"; "9"; "variable/path";
     "π"; String.make 65536 'a'];
  for a = 0 to 255 do
    check_dollar ("$" ^ String.make 1 (Char.chr a)) 0;
    for b = 0 to 255 do
      check_dollar ("$" ^ String.init 2 (function 0 -> Char.chr a | _ -> Char.chr b)) 0
    done
  done;
  let scans = ref 0 in
  let check_scan raw =
    let parens = "prefix (" ^ raw ^ ") suffix" in
    let a = Shell.close_paren parens 7 in
    assert (a = R.close_paren parens 7 && a <= String.length parens);
    let braces = "xx${" ^ raw ^ "}suffix" in
    let b = Shell.close_brace braces 2 in
    assert (b = R.close_brace braces 2);
    Option.iter (fun index -> assert (index < String.length braces)) b;
    check_tilde ("~" ^ raw) 0;
    check_dollar ("$" ^ raw) 0;
    scans := !scans + 2
  in
  List.iter check_scan [""; "(nested)"; "\"a)\""; "'a)'"; "\\)"; "${one:-${two}}";
    "\"a}\\\"b\""; "'"; "\""; "\\"; "\000\255"; String.make 65536 'a'];
  let alphabet = "(){}$\\\"'ab \n\t\255" in
  for _ = 1 to 10000 do
    check_scan (String.init (Random.State.int rng 128) (fun _ -> alphabet.[Random.State.int rng (String.length alphabet)]))
  done;
  assert (try ignore (Shell.close_paren "(" (-1)); false with Invalid_argument _ -> true);
  assert (try ignore (Shell.close_brace "${}" (-1)); false with Invalid_argument _ -> true);
  assert (Shell.close_paren "(" max_int = 1);
  assert (Shell.close_brace "${}" max_int = None);
  List.iter (fun index ->
    assert (try ignore (Shell.tilde_prefix "~" index ~assignment:false); false with Invalid_argument _ -> true))
    [-1; 1; max_int];
  List.iter (fun index ->
    assert (try ignore (Shell.scan_dollar "$" index ~quoted:false ~mark:(fun _ _ -> ()) ~add:ignore); false with Invalid_argument _ -> true))
    [-1; 1; max_int];
  Printf.printf "PASS: %d dollar scans match OCaml emissions, positions and malformed-input errors.\n" !dollars;
  Printf.printf "PASS: %d tilde scans match OCaml with bounded results and checked native indices.\n" !tildes;
  Printf.printf "PASS: %d substitution scans match OCaml; returned indices are bounded and negative native indices rejected.\n" !scans
