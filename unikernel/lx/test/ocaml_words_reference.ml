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
