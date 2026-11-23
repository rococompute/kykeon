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
  incr checked
let () =
  List.iter check [""; "name"; "_"; "x9"; "9x"; "a=b"; "a+=b=c"; "+=x";
    "a++=b"; "a.b=c"; "a=hello world"; "x=\000\255"; "a'b"; "a\\b";
    "\003"; "\004"; "\005"; "\003*\004?\005x"; "line\n\t\r\127"; "π"; "🦉"];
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
  Printf.printf "PASS: %d byte strings match OCaml for seven word policies, including all one/two-byte inputs and large words.\n" !checked
