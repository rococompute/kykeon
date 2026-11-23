(* Frozen original expr_eval from Kykeon 80bec03, with primitive hooks only. *)
let events = ref []
let remaining = ref None
let log event = events := event :: !events; match !remaining with
 | Some 0 -> failwith "injected predicate fault" | Some n -> remaining := Some (n-1) | None -> ()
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

