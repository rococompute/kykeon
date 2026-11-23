(* Frozen original expr_eval from Kykeon 80bec03, with primitive hooks only. *)
let events = ref []
let remaining = ref None
let fault_exception = ref (fun () -> Failure "injected predicate fault")
let log event = events := event :: !events; match !remaining with
 | Some 0 -> raise (!fault_exception ()) | Some n -> remaining := Some (n-1) | None -> ()
let parse_integer text = log ("parse:" ^ text); int_of_string_opt text
let compile_regex text = log ("compile:" ^ text); Regex.compile Regex.Bre text
let execute_regex regex text = log ("execute:" ^ text); Regex.exec regex text
let offset_regex group = log "offset"; Re.Group.offset group 0
let group_regex group number = log ("group:" ^ string_of_int number); Re.Group.get group number
let expr_eval args =
  let st = ref args in
  let peek () = match !st with t :: _ -> Some t | [] -> None in
  let adv () = match !st with _ :: r -> st := r | [] -> () in
  let num s = match parse_integer (String.trim s) with Some v -> v | None -> raise (Failure "non-integer argument") in
  let is_num s = parse_integer (String.trim s) <> None in
  let truth s = s <> "" && s <> "0" in
  let rec p_or () = let l = p_and () in if peek () = Some "|" then (adv (); let r = p_or () in if truth l then l else if truth r then r else "0") else l
  and p_and () = let l = p_cmp () in if peek () = Some "&" then (adv (); let r = p_and () in if truth l && truth r then l else "0") else l
  and p_cmp () =
    let l = p_add () in
    match peek () with
    | Some (("=" | "==" | "!=" | "<" | ">" | "<=" | ">=") as op) ->
        adv ();
        let r = p_add () in
        let c = if is_num l && is_num r then compare (num l) (num r) else compare l r in
        let v = match op with "=" | "==" -> c = 0 | "!=" -> c <> 0 | "<" -> c < 0 | ">" -> c > 0 | "<=" -> c <= 0 | _ -> c >= 0 in
        if v then "1" else "0"
    | _ -> l
  and p_add () =
    let l = ref (p_mul ()) in
    while peek () = Some "+" || peek () = Some "-" do let op = Option.get (peek ()) in adv (); let r = p_mul () in l := string_of_int (if op = "+" then num !l + num r else num !l - num r) done;
    !l
  and p_mul () =
    let l = ref (p_match ()) in
    while peek () = Some "*" || peek () = Some "/" || peek () = Some "%" do
      let op = Option.get (peek ()) in
      adv ();
      let r = num (p_match ()) in
      if r = 0 && op <> "*" then raise (Failure "division by zero");
      l := string_of_int (match op with "*" -> num !l * r | "/" -> num !l / r | _ -> num !l mod r)
    done;
    !l
  and p_match () =
    let l = p_prim () in
    if peek () = Some ":" then (adv (); let r = p_prim () in match_ l r) else l
  and match_ s re =
    match compile_regex re with
    | Error m -> raise (Failure m)
    | Ok r -> (
        match execute_regex r s with
        | Some g when fst (offset_regex g) = 0 -> if r.groups > 0 then (try group_regex g 1 with Not_found -> "") else string_of_int (snd (offset_regex g))
        | _ -> if r.groups > 0 then "" else "0")
  and p_prim () =
    match peek () with
    | Some "(" -> adv (); let v = p_or () in if peek () = Some ")" then adv () else raise (Failure "syntax error: expecting ')'"); v
    | Some "length" -> adv (); string_of_int (String.length (p_prim ()))
    | Some "substr" -> adv (); let s = p_prim () in let p = num (p_prim ()) and l = num (p_prim ()) in if p < 1 || l < 1 || p > String.length s then "" else String.sub s (p - 1) (min l (String.length s - p + 1))
    | Some "index" -> adv (); let s = p_prim () and chars = p_prim () in let rec f i = if i >= String.length s then 0 else if String.contains chars s.[i] then i + 1 else f (i + 1) in string_of_int (f 0)
    | Some "match" -> adv (); let s = p_prim () in let r = p_prim () in match_ s r
    | Some "+" -> adv (); (match peek () with Some t -> adv (); t | None -> raise (Failure "syntax error"))
    | Some t -> adv (); t
    | None -> raise (Failure "syntax error: missing argument")
  in
  match p_or () with
  | v -> if !st <> [] then Error ("syntax error: unexpected argument '" ^ List.hd !st ^ "'") else Ok v
  | exception Failure m -> Error m


open Shell
let arith_io io text = log ("arith:" ^ text); Shell.arith_io io text
let io_get io name = log ("get:" ^ name); Shell.io_get io name
let set_var io name text = log ("set:" ^ name ^ ":" ^ text); Shell.set_var io name text
let compile_predicate text = log ("compile:" ^ text); Regex.compile Regex.Ere text
let predicate_lookup ?follow ~cwd path = log ("lookup:" ^ string_of_bool (Option.value ~default:true follow) ^ ":" ^ cwd ^ ":" ^ path); Vfs.lookup ?follow ~cwd path
let test_eval io ~dbl (args : (string * string) list) =
  let st = ref args in
  let peek k = Option.map fst (List.nth_opt !st k) in
  let consume k = for _ = 1 to k do match !st with _ :: r -> st := r | [] -> () done in
  let lookup ?follow p = predicate_lookup ?follow ~cwd:io.state.State.state_cwd p in
  let int_of ~op s =
    if dbl then (try arith_io io s with Arith_error m -> raise (Failure m))
    else match parse_integer (String.trim s) with Some v -> v | None -> raise (Failure (s ^ ": integer expression expected"))
  in
  let unary op x =
    match op with
    | "-e" | "-a" -> lookup x <> None
    | "-f" -> (match lookup x with Some { kind = File _ | Builtin _; _ } -> true | _ -> false)
    | "-d" -> (match lookup x with Some { kind = Dir _; _ } -> true | _ -> false)
    | "-s" -> (match lookup x with Some ({ kind = File _; _ } as n) -> Vfs.size n > 0 | Some { kind = Dir _ | Builtin _; _ } -> true | _ -> false)
    | "-r" | "-w" | "-O" | "-G" | "-N" -> lookup x <> None
    | "-x" -> (match lookup x with Some ({ kind = File _; _ } as n) -> n.mode land 0o111 <> 0 | Some { kind = Dir _ | Builtin _; _ } -> true | _ -> false)
    | "-L" | "-h" -> (match lookup ~follow:false x with Some { kind = Symlink _; _ } -> true | _ -> false)
    | "-c" -> (match lookup x with Some { kind = Chr _; _ } -> true | _ -> false)
    | "-b" | "-p" | "-S" | "-t" | "-g" | "-u" | "-k" -> false
    | "-n" -> x <> ""
    | "-z" -> x = ""
    | "-v" -> io_get io x <> None
    | "-o" -> (match x with "errexit" -> io.state.State.state_errexit | "nounset" -> io.state.State.state_nounset | "xtrace" -> io.state.State.state_xtrace | "pipefail" -> io.state.State.state_pipefail | _ -> false)
    | _ -> false
  in
  let binary a op b bp =
    match op with
    | "=" | "==" -> if dbl then Glob.matches bp a else a = b
    | "!=" -> if dbl then not (Glob.matches bp a) else a <> b
    | "<" -> a < b
    | ">" -> a > b
    | "-eq" -> int_of ~op a = int_of ~op b
    | "-ne" -> int_of ~op a <> int_of ~op b
    | "-lt" -> int_of ~op a < int_of ~op b
    | "-gt" -> int_of ~op a > int_of ~op b
    | "-le" -> int_of ~op a <= int_of ~op b
    | "-ge" -> int_of ~op a >= int_of ~op b
    | "-nt" -> (match (lookup a, lookup b) with Some x, Some y -> x.mtime > y.mtime | Some _, None -> true | _ -> false)
    | "-ot" -> (match (lookup a, lookup b) with Some x, Some y -> x.mtime < y.mtime | None, Some _ -> true | _ -> false)
    | "-ef" -> (match (lookup a, lookup b) with Some x, Some y -> x == y | _ -> false)
    | "=~" -> (
        (io.state <- State.with_env io.state (List.filter (fun (k, _) -> not (starts_with "BASH_REMATCH" k)) io.state.State.state_env));
        match compile_predicate b with
        | Error m -> raise (Failure ("invalid regular expression: " ^ m))
        | Ok re -> (
            match execute_regex re a with
            | Some g ->
                set_var io "BASH_REMATCH" (group_regex g 0);
                for k = 0 to re.groups do set_var io (Printf.sprintf "BASH_REMATCH[%d]" k) (try group_regex g k with Not_found -> "") done;
                true
            | None -> false))
    | _ -> false
  in
  let unary_ops = [ "-e"; "-a"; "-f"; "-d"; "-s"; "-r"; "-w"; "-x"; "-L"; "-h"; "-n"; "-z"; "-b"; "-c"; "-p"; "-S"; "-t"; "-g"; "-u"; "-k"; "-O"; "-G"; "-N"; "-v"; "-o" ] in
  let binary_ops = [ "="; "=="; "!="; "<"; ">"; "-eq"; "-ne"; "-lt"; "-gt"; "-le"; "-ge"; "-nt"; "-ot"; "-ef" ] @ if dbl then [ "=~" ] else [] in
  let and_op = if dbl then "&&" else "-a" and or_op = if dbl then "||" else "-o" in
  let rec p_or () = let l = p_and () in if peek 0 = Some or_op && List.length !st > 1 then (consume 1; let r = p_or () in l || r) else l
  and p_and () = let l = p_not () in if peek 0 = Some and_op && List.length !st > 1 then (consume 1; let r = p_and () in l && r) else l
  and p_not () = if peek 0 = Some "!" && List.length !st > 1 then (consume 1; not (p_not ())) else primary ()
  and primary () =
    match !st with
    | ("(", _) :: _ :: _ when not (List.length !st >= 3 && List.mem (Option.get (peek 1)) binary_ops) ->
        consume 1;
        let v = p_or () in
        if peek 0 = Some ")" then consume 1 else raise (Failure "missing `)'");
        v
    | (a, _) :: (op, _) :: (b, bp) :: _ when List.mem op binary_ops -> consume 3; binary a op b bp
    | (op, _) :: (x, _) :: _ when List.mem op unary_ops -> consume 2; unary op x
    | (a, _) :: _ -> consume 1; a <> ""
    | [] -> false
  in
  match p_or () with
  | v -> if !st <> [] then Error (Option.get (peek 0) ^ ": unexpected operator") else Ok v
  | exception Failure m -> Error m

