(* Compare numeric/token policies, results, errors and ordered environment
   effects with the original arithmetic implementation. *)
module R = Ocaml_arith_reference
let tokens_checked = ref 0
let expressions_checked = ref 0
let protect f = try Ok (f ()) with
  | Shell.Arith_error text | R.Arith_error text -> Error text
let check_tokens source =
  let expected = protect (fun () -> R.tokenize source) in
  let actual = protect (fun () -> Shell.arith_tokens source) in
  if expected <> actual then failwith ("arithmetic tokens differ for " ^ String.escaped source);
  incr tokens_checked
let check ?(vars = []) source =
  let capture eval =
    let env = ref (vars @ ["x", "7"; "y", "-3"; "alias", "x"; "bad", "nonnumeric";
      "nonnumeric", "13"; "blank", " \t"; "#", "4"; "?", "2"; "1", "9"]) in
    let events = ref [] in
    let get name = events := (`Get name) :: !events; List.assoc_opt name !env in
    let set name value = events := (`Set (name, value)) :: !events;
      env := (name, value) :: List.remove_assoc name !env in
    let result = protect (fun () -> eval ~get ~set source) in
    result, List.rev !events, !env
  in
  if capture R.arith <> capture Shell.arith then
    failwith ("arithmetic result/effects differ for " ^ String.escaped source);
  incr expressions_checked
let () =
  List.iter (fun source -> check_tokens source; check source) [
    ""; " \t\n"; "1+2*3"; "x=y=3"; "x+=(x=4)"; "x+=(x++,x)";
    "x++ + ++x"; "x-- - --x"; "x++,1/0"; "x++,08";
    "++x ? y++"; "alias+=3"; "0 && (1 ? x++ : y++)"; "alias+bad+blank+missing";
    "0 && (x=99,1/0)"; "1 || (x=99,1/0)";
    "x ? y++ : 1/0"; "0 ? 1/0 : ++x"; "1 ? (x=3,x+=2) : y=4";
    "2**3**2"; "-2**2"; "2**-1"; "0**0"; "x/0"; "0 && ++missing";
    "1<<63"; "1<<64"; "1<<(-1)"; "-1>>64"; "-8>>2";
    "${x}+$# + $? + $1"; "$"; "${missing"; "1 ? 2"; "(1+2";
    "1 2"; "1+"; "++1"; "08"; "0b10"; "0o10"; "0xFF";
    "2#"; "2#101"; "16#FF"; "36#Z"; "64#Z@_"; "65#0";
    string_of_int max_int; string_of_int min_int;
    string_of_int max_int ^ "+1"; string_of_int min_int ^ "/-1"
  ];
  List.iter check_tokens ["<<= >>= ** ++ -- <= >= == != && || += -= *= /= %= &= |= ^= << >>";
    "x $x ${ x } $9 $# $? $@"; "1_000 0_1 0x7fff 1#0 64#_ 63#_";
    "4611686018427387904"; "9223372036854775807"; "0x7fffffffffffffff";
    "64#________________________" ];
  let edges = [min_int; min_int + 1; -65; -64; -63; -1; 0; 1; 2; 62; 63; 64; 65; max_int] in
  List.iter (fun a -> List.iter (fun b ->
    List.iter (fun op -> check ~vars:["a", string_of_int a; "b", string_of_int b] ("a" ^ op ^ "b"))
      ["+"; "-"; "*"; "/"; "%"; "<<"; ">>"; "&"; "|"; "^";
       "=="; "!="; "<"; ">"; "<="; ">="; "&&"; "||";
       "="; "+="; "-="; "*="; "/="; "%="; "<<="; ">>="; "&="; "|="; "^="]
  ) edges) edges;
  List.iter (fun base -> List.iter (fun exponent ->
    check ~vars:["a", string_of_int base; "b", string_of_int exponent] "a**b")
    (min_int :: -65 :: -1 :: List.init 129 Fun.id)) edges;
  List.iter check ["2**1000"; "0**1000"; String.concat "," (List.init 1000 (fun _ -> "x++"));
    String.make 64 '(' ^ "x+=1" ^ String.make 64 ')'];
  assert (Shell_arith.parse_go 0 int_of_string_opt string_of_int 0 true [] =
    Shell_arith.Arith_failed "arithmetic parser budget exhausted");
  for base = 2 to 64 do
    for byte = 0 to 255 do
      check_tokens (string_of_int base ^ "#" ^ String.make 1 (Char.chr byte))
    done
  done;
  for a = 0 to 255 do
    check_tokens (String.make 1 (Char.chr a));
    for b = 0 to 255 do check_tokens (String.init 2 (function 0 -> Char.chr a | _ -> Char.chr b)) done
  done;
  let rng = Random.State.make [|0x41524954; 0x534f4d41|] in
  let choose xs = List.nth xs (Random.State.int rng (List.length xs)) in
  let rec expression depth =
    if depth = 0 then choose ["0"; "1"; "7"; "x"; "y"; "alias"; "bad"; "$?"; "16#ff"]
    else
      let nested () = "(" ^ expression (depth - 1) ^ ")" in
      match Random.State.int rng 9 with
      | 0 -> nested () ^ choose ["+"; "-"; "*"; "/"; "%"; "<<"; ">>"; "&"; "|"; "^"] ^ nested ()
      | 1 -> nested () ^ choose ["=="; "!="; "<"; ">"; "<="; ">="; "&&"; "||"] ^ nested ()
      | 2 -> nested () ^ "?" ^ nested () ^ ":" ^ nested ()
      | 3 -> choose ["x="; "x+="; "y-="; "x*="; "x<<="] ^ nested ()
      | 4 -> choose ["-"; "+"; "!"; "~"] ^ nested ()
      | 5 -> "x++," ^ nested () ^ ",++y"
      | 6 -> nested () ^ "**" ^ string_of_int (Random.State.int rng 6)
      | 7 -> nested () ^ "," ^ nested ()
      | _ -> choose ["++x"; "y--"; "0 && (x=42)"; "1 || (y=99)"]
  in
  for _ = 1 to 5000 do check (expression (1 + Random.State.int rng 4)) done;
  let alphabet = "0129xY_#$@{}()+-*/%&|^~!<>=?:, \t\n\000\255" in
  for _ = 1 to 10000 do
    check_tokens (String.init (Random.State.int rng 128) (fun _ -> alphabet.[Random.State.int rng (String.length alphabet)]))
  done;
  Printf.printf "PASS: %d arithmetic token streams and %d results/errors/ordered read-write traces match OCaml.\n"
    !tokens_checked !expressions_checked
