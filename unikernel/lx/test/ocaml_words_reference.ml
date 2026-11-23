(* Original word policies from shell.ml at 4f1286c; test oracle only. *)
let drop k s = String.sub s k (String.length s - k)
let is_name s =
  s <> "" && (match s.[0] with 'A' .. 'Z' | 'a' .. 'z' | '_' -> true | _ -> false) && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) s

(* NAME=value or NAME+=value *)
let assign_parts w =
  match String.index_opt w '=' with
  | Some i when i > 0 ->
      let k = String.sub w 0 i in
      let k, append = if k.[String.length k - 1] = '+' then (String.sub k 0 (String.length k - 1), true) else (k, false) in
      if is_name k then Some (k, append, drop (i + 1) w) else None
  | _ -> None

let is_assign w = assign_parts w <> None

let display s =
  let b = Buffer.create (String.length s) in
  String.iter (fun c -> if c <> '\003' && c <> '\004' then Buffer.add_char b (if c = '\005' then ' ' else c)) s;
  Buffer.contents b

let to_pattern s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i < n then
      match s.[i] with
      | '\003' when i + 1 < n -> Buffer.add_char b s.[i + 1]; go (i + 2)
      | '\004' when i + 1 < n -> Buffer.add_char b '\\'; Buffer.add_char b s.[i + 1]; go (i + 2)
      | '\005' -> Buffer.add_char b ' '; go (i + 1)
      | c -> Buffer.add_char b c; go (i + 1)
  in
  go 0;
  Buffer.contents b

let shell_quote s =
  if s = "" then "''"
  else if String.for_all (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' | '/' | ',' | ':' | '=' | '+' | '@' | '%' -> true | _ -> false) s then s
  else "'" ^ String.concat "'\\''" (String.split_on_char '\'' s) ^ "'"

(* printf %q: backslashes, as bash writes it ($'...' for control characters) *)
let backslash_quote s =
  if s = "" then "''"
  else if String.exists (fun c -> Char.code c < 32 || Char.code c = 127) s then
    "$'" ^ String.concat "" (List.map (fun c -> match c with '\n' -> "\\n" | '\t' -> "\\t" | '\r' -> "\\r" | '\'' -> "\\'" | '\\' -> "\\\\" | c when Char.code c < 32 || Char.code c = 127 -> Printf.sprintf "\\%03o" (Char.code c) | c -> String.make 1 c) (List.of_seq (String.to_seq s))) ^ "'"
  else
    String.concat "" (List.map (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' | '/' | ',' | ':' | '=' | '+' | '@' | '%' -> String.make 1 c | c -> "\\" ^ String.make 1 c) (List.of_seq (String.to_seq s)))

let close_paren src i =
  let n = String.length src in
  let rec go j depth =
    if j >= n then n
    else
      match src.[j] with
      | '(' -> go (j + 1) (depth + 1)
      | ')' -> if depth = 1 then j + 1 else go (j + 1) (depth - 1)
      | '\'' -> (match String.index_from_opt src (j + 1) '\'' with Some k -> go (k + 1) depth | None -> n)
      | '"' -> let rec q k = if k >= n then n else if src.[k] = '\\' then q (k + 2) else if src.[k] = '"' then k + 1 else q (k + 1) in go (q (j + 1)) depth
      | '\\' -> go (j + 2) depth
      | _ -> go (j + 1) depth
  in
  go i 0

(* index of the '}' closing the "${" at i, past nested ${...} and quotes *)
let close_brace src i =
  let n = String.length src in
  let rec go j depth =
    if j >= n then None
    else
      match src.[j] with
      | '}' -> if depth = 0 then Some j else go (j + 1) (depth - 1)
      | '{' when j > 0 && src.[j - 1] = '$' -> go (j + 1) (depth + 1)
      | '\\' -> go (j + 2) depth
      | '"' -> let rec q k = if k >= n then n else if src.[k] = '\\' then q (k + 2) else if src.[k] = '"' then k + 1 else q (k + 1) in go (q (j + 1)) depth
      | _ -> go (j + 1) depth
  in
  go (i + 2) 0

let ansi_c s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i < n then
      if s.[i] = '\\' && i + 1 < n then begin
        let hex c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'f' -> Char.code c - 87 | 'A' .. 'F' -> Char.code c - 55 | _ -> -1 in
        match s.[i + 1] with
        | 'n' -> Buffer.add_char b '\n'; go (i + 2) | 't' -> Buffer.add_char b '\t'; go (i + 2) | 'r' -> Buffer.add_char b '\r'; go (i + 2)
        | 'a' -> Buffer.add_char b '\007'; go (i + 2) | 'b' -> Buffer.add_char b '\b'; go (i + 2) | 'e' | 'E' -> Buffer.add_char b '\027'; go (i + 2)
        | 'f' -> Buffer.add_char b '\012'; go (i + 2) | 'v' -> Buffer.add_char b '\011'; go (i + 2)
        | '\\' -> Buffer.add_char b '\\'; go (i + 2) | '\'' -> Buffer.add_char b '\''; go (i + 2) | '"' -> Buffer.add_char b '"'; go (i + 2)
        | 'x' ->
            let j = ref (i + 2) and v = ref 0 in
            while !j < n && !j < i + 4 && hex s.[!j] >= 0 do v := (!v * 16) + hex s.[!j]; incr j done;
            Buffer.add_char b (Char.chr (!v land 255)); go !j
        | '0' .. '7' ->
            let j = ref (i + 1) and v = ref 0 in
            while !j < n && !j < i + 4 && s.[!j] >= '0' && s.[!j] <= '7' do v := (!v * 8) + Char.code s.[!j] - 48; incr j done;
            Buffer.add_char b (Char.chr (!v land 255)); go !j
        | c -> Buffer.add_char b '\\'; Buffer.add_char b c; go (i + 2)
      end
      else (Buffer.add_char b s.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

let tilde_prefix src i ~assignment =
  let n = String.length src in
  let j = ref (i + 1) in
  while !j < n && (match src.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '.' | '-' | '+' -> true | _ -> false) do incr j done;
  let user = String.sub src (i + 1) (!j - i - 1) in
  let ends = !j >= n || (match src.[!j] with '/' | ' ' | '\t' | '\n' | ';' | '|' | '&' | ')' | '<' | '>' -> true | ':' -> assignment | _ -> false) in
  if ends && (user = "" || user = "+" || user = "-" || not (String.contains user '+')) then Some (user, !j) else None

(* the word so far is NAME= or NAME=...: (tilde-prefixes follow its = and :) *)
let in_assignment so_far =
  let l = String.length so_far in
  l > 0 && (so_far.[l - 1] = '=' || so_far.[l - 1] = ':')
  && (match String.index_opt so_far '=' with Some e -> is_name (String.sub so_far 0 e) || (e > 0 && so_far.[e - 1] = '+' && is_name (String.sub so_far 0 (e - 1))) | None -> false)

let scan_dollar src i ~quoted ~mark ~add =
  let n = String.length src in
  let up c = if quoted then c else Char.uppercase_ascii c in
  if i + 2 < n && src.[i + 1] = '(' && src.[i + 2] = '(' then (
    let j = close_paren src (i + 1) in
    mark (up 'a') (String.sub src (i + 3) (max 0 (j - i - 5)));
    j)
  else if i + 1 < n && src.[i + 1] = '(' then (
    let j = close_paren src (i + 1) in
    mark (up 'c') (String.sub src (i + 2) (max 0 (j - i - 3)));
    j)
  else if i + 1 < n && src.[i + 1] = '{' then
    match close_brace src i with
    | Some j -> mark (up 'v') (String.sub src (i + 2) (j - i - 2)); j + 1
    | None -> add "$"; i + 1
  else if i + 1 < n && src.[i + 1] = '\'' && not quoted then (
    let rec close k = if k >= n then n else if src.[k] = '\\' then close (k + 2) else if src.[k] = '\'' then k else close (k + 1) in
    let j = close (i + 2) in
    add (ansi_c (String.sub src (i + 2) (max 0 (j - i - 2))));
    j + 1)
  else if i + 1 < n && (match src.[i + 1] with '?' | '@' | '*' | '#' | '$' | '!' | '-' | '0' .. '9' -> true | _ -> false) then (
    mark (up 'v') (String.make 1 src.[i + 1]);
    i + 2)
  else
    let j = ref (i + 1) in
    while !j < n && (match src.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr j done;
    if !j = i + 1 then (add "$"; i + 1) else (mark (up 'v') (String.sub src (i + 1) (!j - i - 1)); !j)

let encode src =
  let n = String.length src in
  let b = Buffer.create n in
  let mark k p = Buffer.add_char b '\001'; Buffer.add_char b k; Buffer.add_string b p; Buffer.add_char b '\002' in
  let add s = Buffer.add_string b s in
  let rec dq i =
    if i >= n then n
    else if src.[i] = '"' then i + 1
    else if src.[i] = '\\' && i + 1 < n && (match src.[i + 1] with '"' | '\\' | '$' | '`' -> true | _ -> false) then (Buffer.add_char b src.[i + 1]; dq (i + 2))
    else if src.[i] = '$' then dq (scan_dollar src i ~quoted:true ~mark ~add)
    else if src.[i] = '`' then (let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in mark 'c' (String.sub src (i + 1) (max 0 (j - i - 1))); dq (j + 1))
    else (Buffer.add_char b src.[i]; dq (i + 1))
  in
  let rec go i =
    if i < n then
      match src.[i] with
      | '\'' -> (match String.index_from_opt src (i + 1) '\'' with Some j -> add (String.sub src (i + 1) (j - i - 1)); go (j + 1) | None -> add (drop (i + 1) src))
      | '"' -> go (dq (i + 1))
      | '\\' when i + 1 < n -> Buffer.add_char b src.[i + 1]; go (i + 2)
      | '$' -> go (scan_dollar src i ~quoted:false ~mark ~add)
      | '`' -> let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in mark 'C' (String.sub src (i + 1) (max 0 (j - i - 1))); go (j + 1)
      | ('*' | '?' | '[') as c -> Buffer.add_char b '\003'; Buffer.add_char b c; go (i + 1)
      | '~' when i = 0 -> (match tilde_prefix src i ~assignment:false with Some (u, j) -> mark 't' u; go j | None -> Buffer.add_char b '~'; go (i + 1))
      | c -> Buffer.add_char b c; go (i + 1)
  in
  go 0;
  Buffer.contents b
