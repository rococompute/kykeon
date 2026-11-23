(* Compare the Soma parser with the original OCaml parser, using the same
   production lexer. No parsed command is executed by this test. *)
module P = Shell_parser
module R = Ocaml_parser_reference

let old_token = function
  | P.W word -> `W word | P.Op op -> `Op op | P.Redir op -> `Redir op
  | P.Heredoc slot -> `Heredoc slot

let rec old_command = function
  | P.Simple items -> R.Simple (List.map old_token items)
  | P.Not body -> R.Not (old_command body)
  | P.Group (body, rd) -> R.Group (old_block body, List.map old_token rd)
  | P.Subshell (body, rd) -> R.Subshell (old_block body, List.map old_token rd)
  | P.If (arms, otherwise, rd) ->
      R.If (List.map (fun (a, b) -> old_block a, old_block b) arms, old_block otherwise, List.map old_token rd)
  | P.While (until, condition, body, rd) ->
      R.While (until, old_block condition, old_block body, List.map old_token rd)
  | P.For (name, words, body, rd) ->
      R.For (name, Option.map (List.map old_token) words, old_block body, List.map old_token rd)
  | P.Case (subject, arms, rd) ->
      R.Case (old_token subject, List.map (fun (ps, body) -> List.map old_token ps, old_block body) arms,
              List.map old_token rd)
  | P.Func (name, body) -> R.Func (name, old_command body)
and old_chain (first, rest) =
  List.map old_command first, List.map (fun (op, p) -> op, List.map old_command p) rest
and old_block body = List.map old_chain body

let checked = ref 0
let check source =
  let tokens = Shell.lex source in
  let expected, remaining = R.parse (List.map old_token tokens) in
  match P.parse tokens with
  | None -> failwith ("Soma parser exhausted its budget for: " ^ source)
  | Some (script, cursor) ->
      if old_block script <> expected then failwith ("Parser tree differs for: " ^ source);
      if List.map old_token cursor.P.remaining <> remaining then
        failwith ("Remaining stream differs for: " ^ source);
      assert (cursor.P.position = List.length tokens - List.length remaining);
      incr checked

let () =
  List.iter check [
    ""; "; ;\n"; "echo hello"; "! false"; "time echo x"; "time";
    "echo a | cat && true || false"; "if true; then echo yes; fi";
    "if false; then :; elif true; then echo two; else echo three; fi >out";
    "while false; do echo x; done"; "until true; do :; done 2>err";
    "for x in a b c; do echo $x; done"; "for x; do :; done";
    "case x in (a|b) echo one;; *) echo two;; esac";
    "case x in esac"; "{ echo x; } >out"; "(echo x; echo y) 2>err";
    "f() { echo $1; }; f hello"; "function f() { :; }; f";
    "function f { :; }"; "echo $(if true; then echo x; fi)";
    "cat <<EOF\nhello $x\nEOF\n"; "cat <<'EOF' <<-MORE\nfirst\nEOF\n\tsecond\nMORE\n";
    "[[ x == x && y != z ]] && echo yes"; "x=(); x=(one two); echo ${x:-a}";
    "echo x |& cat"; "echo a &>out; echo b &>>out";
    "{ echo one; } 2>&1 >out"; "echo 'case then do ;;'";
    (* Preserve the original permissive handling of incomplete forms. *)
    "if true"; "for"; "function"; "case"; "echo a ) echo b"
  ];
  let rng = Random.State.make [|0x534f4d41; 0x50415253|] in
  let rec script depth =
    if depth = 0 then List.nth ["echo alpha"; ":"; "false"; "x=value"; "printf '%s' beta"] (Random.State.int rng 5)
    else match Random.State.int rng 10 with
    | 0 -> "if " ^ script (depth - 1) ^ "; then " ^ script (depth - 1) ^ "; else :; fi"
    | 1 -> "while " ^ script (depth - 1) ^ "; do " ^ script (depth - 1) ^ "; done"
    | 2 -> "for item in one two; do " ^ script (depth - 1) ^ "; done"
    | 3 -> "case value in (one|two) " ^ script (depth - 1) ^ ";; *) :;; esac"
    | 4 -> "{ " ^ script (depth - 1) ^ "; } >output"
    | 5 -> "(" ^ script (depth - 1) ^ ")"
    | 6 -> "f() { " ^ script (depth - 1) ^ "; }; f"
    | 7 -> "! " ^ script (depth - 1)
    | 8 -> script (depth - 1) ^ " | " ^ script (depth - 1) ^ " && true || false"
    | _ -> script (depth - 1) ^ "; " ^ script (depth - 1)
  in
  for _ = 1 to 3000 do check (script (1 + Random.State.int rng 5)) done;
  List.iter (fun depth -> check (String.concat "" (List.init depth (fun _ -> "{ ")) ^
    "echo deep" ^ String.concat "" (List.init depth (fun _ -> "; }")))) [8; 32; 128];
  let slot = ref "body" in
  (match P.parse [P.W "cat"; P.Heredoc slot] with
  | Some ([([P.Simple [_; P.Heredoc actual]], [])], _) -> assert (actual == slot)
  | _ -> assert false);
  assert (!slot = "body");
  let state = {P.remaining = [P.W "echo"]; position = 0} in
  assert (P.parse_cmd 0 [] state = None);
  assert (P.parse_list 0 [] state = None);
  (* Arbitrary tokens only exercise the bounded parser, not the old oracle. *)
  let pool = [P.W "if"; P.W "then"; P.W "fi"; P.W "case"; P.W "esac";
              P.W "echo"; P.Op "|"; P.Op ";"; P.Op ")"; P.Op "{"; P.Redir ">"] in
  for _ = 1 to 2000 do
    let tokens = List.init (Random.State.int rng 32) (fun _ -> List.nth pool (Random.State.int rng (List.length pool))) in
    match P.parse tokens with
    | None -> ()
    | Some (_, cursor) -> assert (cursor.P.position <= List.length tokens)
  done;
  Printf.printf "PASS: %d parser trees and remaining streams match OCaml; heredoc identity, deep nesting, zero-fuel rejection and 2000 arbitrary token streams checked.\n" !checked
