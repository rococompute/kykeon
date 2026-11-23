(* Original arithmetic at 0d64685; test oracle only. *)
exception Arith_error of string
let drop k s = String.sub s k (String.length s - k)
let tokenize expr =
  let n = String.length expr in
  let toks = ref [] in
  let ops3 = [ "<<="; ">>=" ] and ops2 = [ "**"; "++"; "--"; "<="; ">="; "=="; "!="; "&&"; "||"; "+="; "-="; "*="; "/="; "%="; "&="; "|="; "^="; "<<"; ">>" ] in
  let i = ref 0 in
  let name_char c = match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false in
  while !i < n do
    let c = expr.[!i] in
    if c = ' ' || c = '\t' || c = '\n' then incr i
    else if c >= '0' && c <= '9' then begin
      let j = ref !i in
      while !j < n && (name_char expr.[!j] || expr.[!j] = '#' || expr.[!j] = '@') do incr j done;
      let s = String.sub expr !i (!j - !i) in
      let v =
        match String.index_opt s '#' with
        | Some k -> (
            match int_of_string_opt (String.sub s 0 k) with
            | Some base when base >= 2 && base <= 64 ->
                let digit c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'z' -> Char.code c - 87 | 'A' .. 'Z' -> if base <= 36 then Char.code c - 55 else Char.code c - 29 | '@' -> 62 | '_' -> 63 | _ -> 99 in
                String.fold_left (fun acc c -> match acc with Some a when digit c < base -> Some ((a * base) + digit c) | _ -> None) (Some 0) (drop (k + 1) s)
            | _ -> None)
        | None ->
            if String.length s > 2 && s.[0] = '0' && (s.[1] = 'x' || s.[1] = 'X') then int_of_string_opt s
            else if String.length s > 1 && s.[0] = '0' then int_of_string_opt ("0o" ^ drop 1 s)
            else int_of_string_opt s
      in
      (match v with Some v -> toks := `N v :: !toks | None -> raise (Arith_error (s ^ ": value too great for base (error token is \"" ^ s ^ "\")")));
      i := !j
    end
    else if c = '$' || c = '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') then begin
      let i0 = if c = '$' then !i + 1 else !i in
      if c = '$' && i0 < n && expr.[i0] = '{' then (
        match String.index_from_opt expr i0 '}' with
        | Some e -> toks := `V (String.sub expr (i0 + 1) (e - i0 - 1)) :: !toks; i := e + 1
        | None -> raise (Arith_error "bad substitution"))
      else if c = '$' && i0 < n && (match expr.[i0] with '#' | '?' | '0' .. '9' -> true | _ -> false) then (toks := `V (String.make 1 expr.[i0]) :: !toks; i := i0 + 1)
      else begin
        let j = ref i0 in
        while !j < n && name_char expr.[!j] do incr j done;
        toks := `V (String.sub expr i0 (!j - i0)) :: !toks;
        i := !j
      end
    end
    else begin
      let op =
        if !i + 3 <= n && List.mem (String.sub expr !i 3) ops3 then String.sub expr !i 3
        else if !i + 2 <= n && List.mem (String.sub expr !i 2) ops2 then String.sub expr !i 2
        else String.make 1 c
      in
      toks := `O op :: !toks;
      i := !i + String.length op
    end
  done;
  List.rev !toks

let arith ~get ~set expr =
  let st = ref (tokenize expr) in
  let peek () = match !st with t :: _ -> Some t | [] -> None in
  let adv () = match !st with _ :: r -> st := r | [] -> () in
  let b x = if x then 1 else 0 in
  let value live name =
    if not live then 0
    else
      match get name with
      | None -> 0
      | Some v -> (
          let v = String.trim v in
          if v = "" then 0
          else match int_of_string_opt v with Some x -> x | None -> (match get v with Some w -> Option.value (int_of_string_opt (String.trim w)) ~default:0 | None -> 0))
  in
  let div live a c f = if c = 0 then (if live then raise (Arith_error "division by 0 (error token is \"0\")") else 0) else f a c in
  let rec comma live =
    let v = ref (assign live) in
    while peek () = Some (`O ",") do adv (); v := assign live done;
    !v
  and assign live =
    match !st with
    | `V name :: `O (("=" | "+=" | "-=" | "*=" | "/=" | "%=" | "<<=" | ">>=" | "&=" | "|=" | "^=") as op) :: rest ->
        st := rest;
        let r = assign live in
        if not live then 0
        else
          let cur () = value live name in
          let v =
            match op with
            | "=" -> r | "+=" -> cur () + r | "-=" -> cur () - r | "*=" -> cur () * r
            | "/=" -> div live (cur ()) r ( / ) | "%=" -> div live (cur ()) r ( mod )
            | "<<=" -> cur () lsl r | ">>=" -> cur () asr r | "&=" -> cur () land r | "|=" -> cur () lor r | _ -> cur () lxor r
          in
          set name (string_of_int v);
          v
    | _ -> ternary live
  and ternary live =
    let c = lor_ live in
    if peek () = Some (`O "?") then begin
      adv ();
      let a = comma (live && c <> 0) in
      if peek () <> Some (`O ":") then raise (Arith_error "`:' expected for conditional expression");
      adv ();
      let e = ternary (live && c = 0) in
      if c <> 0 then a else e
    end
    else c
  and lor_ live = let l = ref (land_ live) in while peek () = Some (`O "||") do adv (); let r = land_ (live && !l = 0) in l := b (!l <> 0 || r <> 0) done; !l
  and land_ live = let l = ref (bitor live) in while peek () = Some (`O "&&") do adv (); let r = bitor (live && !l <> 0) in l := b (!l <> 0 && r <> 0) done; !l
  and binary ops next live =
    let l = ref (next live) in
    let rec loop () = match peek () with Some (`O o) when List.mem_assoc o ops -> adv (); let r = next live in l := (List.assoc o ops) live !l r; loop () | _ -> () in
    loop ();
    !l
  and bitor live = binary [ ("|", fun _ a c -> a lor c) ] bitxor live
  and bitxor live = binary [ ("^", fun _ a c -> a lxor c) ] bitand live
  and bitand live = binary [ ("&", fun _ a c -> a land c) ] equality live
  and equality live = binary [ ("==", fun _ a c -> b (a = c)); ("!=", fun _ a c -> b (a <> c)) ] relation live
  and relation live = binary [ ("<", fun _ a c -> b (a < c)); (">", fun _ a c -> b (a > c)); ("<=", fun _ a c -> b (a <= c)); (">=", fun _ a c -> b (a >= c)) ] shift live
  and shift live = binary [ ("<<", fun _ a c -> a lsl c); (">>", fun _ a c -> a asr c) ] additive live
  and additive live = binary [ ("+", fun _ a c -> a + c); ("-", fun _ a c -> a - c) ] multiplicative live
  and multiplicative live = binary [ ("*", fun _ a c -> a * c); ("/", fun lv a c -> div lv a c ( / )); ("%", fun lv a c -> div lv a c ( mod )) ] power live
  and power live =
    let base = unary live in
    if peek () = Some (`O "**") then (adv (); let e = power live in let rec pw a k = if k <= 0 then 1 else a * pw a (k - 1) in pw base e) else base
  and unary live =
    match peek () with
    | Some (`O "-") -> adv (); - unary live
    | Some (`O "+") -> adv (); unary live
    | Some (`O "!") -> adv (); b (unary live = 0)
    | Some (`O "~") -> adv (); lnot (unary live)
    | Some (`O (("++" | "--") as op)) -> (
        adv ();
        match peek () with
        | Some (`V name) -> adv (); let v = value live name + if op = "++" then 1 else -1 in if live then set name (string_of_int v); v
        | _ -> raise (Arith_error "syntax error: operand expected"))
    | _ -> postfix live
  and postfix live =
    match peek () with
    | Some (`V name) -> (
        adv ();
        match peek () with
        | Some (`O (("++" | "--") as op)) -> adv (); let v = value live name in if live then set name (string_of_int (v + if op = "++" then 1 else -1)); v
        | _ -> value live name)
    | Some (`N v) -> adv (); v
    | Some (`O "(") -> adv (); let v = comma live in if peek () <> Some (`O ")") then raise (Arith_error "missing `)'"); adv (); v
    | None -> raise (Arith_error "syntax error: operand expected (error token is \"\")")
    | Some (`O o) -> raise (Arith_error ("syntax error: operand expected (error token is \"" ^ o ^ "\")"))
  in
  if !st = [] then 0
  else
    let v = comma true in
    match !st with
    | [] -> v
    | `O o :: _ -> raise (Arith_error ("syntax error in expression (error token is \"" ^ o ^ "\")"))
    | _ -> raise (Arith_error "syntax error in expression")

