(* Compare the lifted original parameter policy with Soma, including the
   exact order of variable, nested-expansion, arithmetic and error effects. *)
open Lwt.Infix
module R = Ocaml_expand_reference
let checked = ref 0
let capture original ~vars ~nounset ~pos spec =
  let env = ref (vars @ ["v", "Abc abc.txt"; "empty", ""; "arr", "one two";
    "arr[z]", "element"; "alias", "v"; "x", "2"; "y", "-1"; "p", "a*";
    "max", string_of_int max_int; "min", string_of_int min_int]) in
  let events = ref [] in
  let event e = events := e :: !events in
  let get name = event (`Get name); List.assoc_opt name !env in
  let set name value = event (`Set (name, value)); env := (name, value) :: List.remove_assoc name !env in
  let word text = Lwt.pause () >|= fun () ->
    event (`Word text);
    if text = "$read" then Option.value (get "x") ~default:""
    else if text = "$empty" then ""
    else if text = "$mutation" then (set "x" "9"; "mutated")
    else text
  in
  let pattern text = Lwt.pause () >|= fun () ->
    event (`Pattern text); if text = "$pat" then Option.value (get "p") ~default:"" else text
  in
  let arith text = event (`Arithmetic text);
    if original then Ocaml_arith_reference.arith ~get ~set text else Shell.arith ~get ~set text
  in
  let report_error text = Lwt.pause () >|= fun () -> event (`Error text) in
  let eval () = if original then R.var_value ~get ~set ~nounset ~pos ~word ~pattern ~arith ~report_error spec
    else Shell.parameter_value ~get ~set ~nounset ~pos ~word ~pattern ~arith ~report_error spec in
  let result = try Ok (Lwt_main.run (eval ())) with
    | R.Unbound name | Shell.Unbound name -> Error (`Unbound name)
    | R.Exit_shell status | Shell.Exit_shell status -> Error (`Exit status)
  in
  result, List.rev !events, !env
let check ?(vars = []) ?(nounset = false) ?(pos = ["one"; "two words"; "last"]) spec =
  let expected = capture true ~vars ~nounset ~pos spec in
  let actual = capture false ~vars ~nounset ~pos spec in
  if expected <> actual then failwith ("parameter result/effects differ for " ^ String.escaped spec);
  incr checked
let () =
  List.iter (fun spec -> check spec; check ~nounset:true spec; check ~pos:[] spec) [
    ""; "v"; "missing"; "#v"; "#missing"; "#@"; "#arr[@]"; "#arr[*]";
    "!alias"; "!missing"; "arr[0]"; "arr[@]"; "arr[*]"; "arr[z]"; "arr[1]";
    "v:-$mutation"; "missing:=$mutation"; "empty=$mutation"; "empty:=$mutation";
    "missing:?"; "missing?"; "empty:?$empty"; "missing:?$mutation";
    "v:1:3"; "v: -4:2"; "v:1:-2"; "v:1:max"; "v:min:max";
    "v:(x=2,1/0):x"; "v:1:(x=3,1/0)"; "@:0:2"; "@:1:2"; "@: -2:1";
    "v#a*"; "v##*c"; "v%.*"; "v%%*c*"; "v/$pat/$mutation";
    "v//?/_"; "v/#*/R"; "v/%*/R"; "v/abc"; "v/a\\/b/R";
    "v^^"; "v^"; "v,,"; "v,"; "v@Q"; "v@Qignored"; "v["; "v[]";
    "##abc"; "#%abc"; "!!"; "@}"; "0"; "1"; "#"; "?"; "$"; "!"; "-"
  ];
  let operations = [""; ":-fallback"; "-fallback"; ":=default"; "=default";
    ":+$mutation"; "+$mutation"; ":?failure"; "?failure"; ":?"; "?";
    ":0"; ":1"; ": -2"; ":2:3"; ":0:-1"; ":max:min";
    "#a*"; "##a*"; "%*b"; "%%*b"; "/a/R"; "//a/R"; "/#a/R"; "/%a/R";
    "/a*/$read"; "/[[:alpha:]]/R"; "/a\\/b/R"; "/"; "//";
    "^^"; "^"; ",,"; ","; "@Q"; "unknown"] in
  List.iter (fun value -> List.iter (fun name -> List.iter (fun op ->
    check ~vars:["v", value] (name ^ op);
    check ~vars:["v", value] ~nounset:true (name ^ op)
  ) operations) ["v"; "empty"; "missing"; "arr[0]"; "arr[@]"; "arr[1]"; "@"; "*"])
    [""; "abcabc"; "A b/c.txt"; "\000\255'\\\n"];
  for a = 0 to 255 do
    check (String.make 1 (Char.chr a));
    for b = 0 to 255 do check (String.init 2 (function 0 -> Char.chr a | _ -> Char.chr b)) done;
    let value = String.make 1 (Char.chr a) in
    List.iter (fun op -> check ~vars:["v", value] ("v" ^ op)) ["^^"; "^"; ",,"; ","; "@Q"]
  done;
  let rng = Random.State.make [|0x45585041; 0x534f4d41|] in
  let alphabet = "abv19_@*#%!?$-+:=,[]/\\'\" \t\n\000\255" in
  for _ = 1 to 10000 do
    check ~nounset:(Random.State.bool rng)
      (String.init (Random.State.int rng 64) (fun _ -> alphabet.[Random.State.int rng (String.length alphabet)]))
  done;
  List.iter (fun value -> List.iter (fun op -> check ~vars:["v", value] ("v" ^ op))
    [""; "^^"; "^"; ",,"; ","; "@Q"; ":0:10"; "/#*/R"; "/%*/R"])
    [String.make (1024 * 1024) 'a'; String.init 65536 (fun i -> Char.chr (i mod 256))];
  Printf.printf "PASS: %d parameter results, errors, environments and ordered effects match OCaml.\n" !checked

let () =
 let key = Lwt.new_key () in
 let fault = Failure (Bytes.to_string (Bytes.of_string "nested provider fault")) in
 let run expand mode =
  let events = ref [] in
  let pending, wake = Lwt.task () in
  Lwt.on_cancel pending (fun () -> events := ("cancel", Lwt.get key) :: !events);
  let word text =
   events := (text, Lwt.get key) :: !events;
   match mode with
   | 0 -> raise fault
   | 1 -> Lwt.fail fault
   | 2 | 3 -> pending
   | _ -> Lwt.return text in
  let evaluate () =
   expand ~nounset:false ~pos:[] ~get:(fun _ -> None) ~set:(fun _ _ -> ())
    ~word ~pattern:word ~arith:(fun _ -> assert false)
    ~report_error:(fun _ -> assert false) "missing:-native" in
  let state promise = match Lwt.state promise with
   | Lwt.Sleep -> "sleep"
   | Lwt.Return value -> value
   | Lwt.Fail error when error == fault -> "rejected"
   | Lwt.Fail Lwt.Canceled -> "canceled"
   | Lwt.Fail error -> raise error in
  let result =
   match Lwt.with_value key (Some "caller") evaluate with
   | exception error when error == fault -> "thrown","thrown"
   | promise ->
       let before = state promise in
       if mode = 2 then Lwt.wakeup wake "done"
       else if mode = 3 then Lwt.cancel promise;
       before,state promise in
  result,List.rev !events in
 for mode = 0 to 4 do
  assert (run (fun ~nounset ~pos ~get ~set -> R.var_value ~get ~set ~nounset ~pos) mode = run Shell.parameter_value mode)
 done;
 print_endline "PASS: parameter expansion preserves nested promise phases, exact faults and saved Lwt scope."

let () =
  let writes = ref [] in
  let set key value = writes := (key, value) :: !writes; 17 in
  let word = Lwt.return in
  let get _ = None and report_error _ = Lwt.return_unit in
  let arith _ = 0 in
  let result = Shell.parameter_value ~nounset:false ~pos:[] ~get ~set ~word
      ~pattern:word ~arith ~report_error "unset:=value" in
  assert (Lwt.state result = Lwt.Return "value" && !writes = ["unset", "value"])
