let calls : (string*string list)list ref=ref []
let call name args=calls:=(name,args)::!calls
let int_of_string_opt text=call "int-opt" [text];Stdlib.int_of_string_opt text
let int_of_string text=call "int-strict" [text];Stdlib.int_of_string text
let string_of_int value=call "decimal" [Stdlib.string_of_int value];Stdlib.string_of_int value
let float_of_string_opt text=call "float-opt" [text];Stdlib.float_of_string_opt text
let float_of_int value=call "float-of-int" [Stdlib.string_of_int value];Stdlib.float_of_int value
let octal value=call "octal" [Stdlib.string_of_int value];Printf.sprintf "%o" value
let hex value=call "hex" [Stdlib.string_of_int value];Printf.sprintf "%x" value
let upper_hex value=call "upper-hex" [Stdlib.string_of_int value];Printf.sprintf "%X" value
let float_call name precision value=call name [Stdlib.string_of_int precision;Int64.to_string(Int64.bits_of_float value)]
let fixed precision value=float_call "fixed" precision value;Printf.sprintf "%.*f" precision value
let scientific precision value=float_call "scientific" precision value;Printf.sprintf "%.*e" precision value
let general precision value=float_call "general" precision value;Printf.sprintf "%.*g" precision value
(* Original pure output helpers frozen at 3af2f90. Never linked into the image. *)
let starts_with=Cmd.starts_with
let drop=Cmd.drop
let backslash_quote=Ocaml_words_reference.backslash_quote
let opt_flags args =
  let rec go fl = function
    | a :: r when String.length a > 1 && a.[0] = '-' && a <> "--" ->
        go (fl @ List.init (String.length a - 1) (fun i -> a.[i + 1])) r
    | "--" :: r -> (fl, r)
    | r -> (fl, r)
  in
  go [] args

let has fl c = List.mem c fl

(* echo -e / printf %b escapes; true if \c stopped the output *)
let echo_escapes s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i >= n then false
    else if s.[i] = '\\' && i + 1 < n then
      match s.[i + 1] with
      | 'c' -> true
      | '0' ->
          let j = ref (i + 2) and v = ref 0 in
          while !j < n && !j < i + 5 && s.[!j] >= '0' && s.[!j] <= '7' do v := (!v * 8) + Char.code s.[!j] - 48; incr j done;
          Buffer.add_char b (Char.chr (!v land 255)); go !j
      | 'x' ->
          let hex c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'f' -> Char.code c - 87 | 'A' .. 'F' -> Char.code c - 55 | _ -> -1 in
          let j = ref (i + 2) and v = ref 0 in
          while !j < n && !j < i + 4 && hex s.[!j] >= 0 do v := (!v * 16) + hex s.[!j]; incr j done;
          if !j = i + 2 then (Buffer.add_string b "\\x"; go (i + 2)) else (Buffer.add_char b (Char.chr (!v land 255)); go !j)
      | c ->
          (match c with
          | 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | 'r' -> Buffer.add_char b '\r' | 'a' -> Buffer.add_char b '\007'
          | 'b' -> Buffer.add_char b '\b' | 'e' | 'E' -> Buffer.add_char b '\027' | 'f' -> Buffer.add_char b '\012' | 'v' -> Buffer.add_char b '\011'
          | '\\' -> Buffer.add_char b '\\'
          | c -> Buffer.add_char b '\\'; Buffer.add_char b c);
          go (i + 2)
    else (Buffer.add_char b s.[i]; go (i + 1))
  in
  let stop = go 0 in
  (Buffer.contents b, stop)

let printf_format fmt args =
  let b = Buffer.create 64 in
  let args = ref args and consumed = ref false and errors = ref [] and stop = ref false in
  let next () = match !args with x :: r -> args := r; consumed := true; Some x | [] -> None in
  let n = String.length fmt in
  let to_int s =
    let s = String.trim s in
    if s = "" then Some 0
    else if String.length s >= 2 && (s.[0] = '\'' || s.[0] = '"') then Some (Char.code s.[1])
    else match int_of_string_opt s with Some v -> Some v | None -> (match int_of_string_opt (if String.length s > 1 && s.[0] = '0' then "0o" ^ drop 1 s else s) with Some v -> Some v | None -> None)
  in
  let int_arg a = match a with None -> 0 | Some a -> (match to_int a with Some v -> v | None -> errors := (a ^ ": invalid number") :: !errors; 0) in
  let float_arg a = match a with None -> 0. | Some a -> (match float_of_string_opt (String.trim a) with Some v -> v | None -> (match to_int a with Some v -> float_of_int v | None -> errors := (a ^ ": invalid number") :: !errors; 0.)) in
  let pad ~left ~zero width s =
    let len = String.length s in
    if width <= len then s
    else if left then s ^ String.make (width - len) ' '
    else if zero then
      let sign, rest = if s <> "" && (s.[0] = '-' || s.[0] = '+' || s.[0] = ' ') then (String.make 1 s.[0], drop 1 s) else ("", s) in
      let pfx, rest = if starts_with "0x" rest || starts_with "0X" rest then (String.sub rest 0 2, drop 2 rest) else ("", rest) in
      sign ^ pfx ^ String.make (width - len) '0' ^ rest
    else String.make (width - len) ' ' ^ s
  in
  let pass () =
    let rec go i =
      if i < n && not !stop then
        if fmt.[i] = '\\' && i + 1 < n then begin
          let hex c = match c with '0' .. '9' -> Some (Char.code c - 48) | 'a' .. 'f' -> Some (Char.code c - 87) | 'A' .. 'F' -> Some (Char.code c - 55) | _ -> None in
          let oct c = match c with '0' .. '7' -> Some (Char.code c - 48) | _ -> None in
          let digits conv base maxd j =
            let rec go j v k = if k < maxd && j < n then (match conv fmt.[j] with Some d -> go (j + 1) ((v * base) + d) (k + 1) | None -> (v, j, k)) else (v, j, k) in
            go j 0 0
          in
          match fmt.[i + 1] with
          | 'n' -> Buffer.add_char b '\n'; go (i + 2)
          | 't' -> Buffer.add_char b '\t'; go (i + 2)
          | 'r' -> Buffer.add_char b '\r'; go (i + 2)
          | 'a' -> Buffer.add_char b '\007'; go (i + 2)
          | 'b' -> Buffer.add_char b '\b'; go (i + 2)
          | 'f' -> Buffer.add_char b '\012'; go (i + 2)
          | 'v' -> Buffer.add_char b '\011'; go (i + 2)
          | 'e' | 'E' -> Buffer.add_char b '\027'; go (i + 2)
          | '\\' -> Buffer.add_char b '\\'; go (i + 2)
          | '"' -> Buffer.add_char b '"'; go (i + 2)
          | 'c' -> stop := true
          | 'x' -> (
              match digits hex 16 2 (i + 2) with
              | v, j, k when k > 0 -> Buffer.add_char b (Char.chr (v land 255)); go j
              | _ -> Buffer.add_string b "\\x"; go (i + 2))
          | '0' .. '7' ->
              let start = if fmt.[i + 1] = '0' then i + 2 else i + 1 in
              let v, j, _ = digits oct 8 3 start in
              Buffer.add_char b (Char.chr (v land 255)); go j
          | c -> Buffer.add_char b '\\'; Buffer.add_char b c; go (i + 2)
        end
        else if fmt.[i] = '%' && i + 1 < n then begin
          if fmt.[i + 1] = '%' then (Buffer.add_char b '%'; go (i + 2))
          else begin
            let j = ref (i + 1) in
            let flags = Buffer.create 4 in
            while !j < n && String.contains "-+ #0" fmt.[!j] do Buffer.add_char flags fmt.[!j]; incr j done;
            let flags = Buffer.contents flags in
            let number () =
              if !j < n && fmt.[!j] = '*' then (incr j; Some (int_arg (next ())))
              else (let s = !j in while !j < n && fmt.[!j] >= '0' && fmt.[!j] <= '9' do incr j done; if !j > s then Some (int_of_string (String.sub fmt s (!j - s))) else None)
            in
            let width = number () in
            let prec = if !j < n && fmt.[!j] = '.' then (incr j; Some (Option.value (number ()) ~default:0)) else None in
            (* length modifiers are accepted and ignored *)
            while !j < n && String.contains "hlLjzt" fmt.[!j] do incr j done;
            if !j >= n then (Buffer.add_string b (String.sub fmt i (n - i)); go n)
            else begin
              let conv = fmt.[!j] in
              let left = String.contains flags '-' and zero = String.contains flags '0' in
              let width = match width with Some w when w < 0 -> -w | Some w -> w | None -> 0 in
              let left = left || (match width with _ -> false) in
              let signed v = if v >= 0 && String.contains flags '+' then "+" ^ string_of_int v else if v >= 0 && String.contains flags ' ' then " " ^ string_of_int v else string_of_int v in
              let min_digits s = match prec with Some p when String.length s < p -> String.make (p - String.length s) '0' ^ s | _ -> s in
              let body =
                match conv with
                | 's' -> let s = Option.value (next ()) ~default:"" in (match prec with Some p when p < String.length s -> String.sub s 0 p | _ -> s)
                | 'b' -> let s, st = echo_escapes (Option.value (next ()) ~default:"") in if st then stop := true; s
                | 'q' -> backslash_quote (Option.value (next ()) ~default:"")
                | 'c' -> (match next () with Some s when s <> "" -> String.make 1 s.[0] | _ -> "")
                | 'd' | 'i' | 'u' -> let v = int_arg (next ()) in let s = signed v in if v < 0 then "-" ^ min_digits (drop 1 s) else min_digits s
                | 'o' -> let v = int_arg (next ()) in (if String.contains flags '#' && v <> 0 then "0" else "") ^ min_digits (octal v)
                | 'x' -> let v = int_arg (next ()) in (if String.contains flags '#' && v <> 0 then "0x" else "") ^ min_digits (hex v)
                | 'X' -> let v = int_arg (next ()) in (if String.contains flags '#' && v <> 0 then "0X" else "") ^ min_digits (upper_hex v)
                | 'f' | 'F' -> let v = float_arg (next ()) in let s = fixed (Option.value prec ~default:6) v in if v >= 0. && String.contains flags '+' then "+" ^ s else s
                | 'e' | 'E' -> let v = float_arg (next ()) in let s = scientific (Option.value prec ~default:6) v in if conv = 'E' then String.uppercase_ascii s else s
                | 'g' | 'G' -> let v = float_arg (next ()) in let s = general (Option.value prec ~default:6) v in if conv = 'G' then String.uppercase_ascii s else s
                | c -> errors := Printf.sprintf "%%%c: invalid directive" c :: !errors; ""
              in
              let numeric = String.contains "diuoxXfFeEgG" conv in
              Buffer.add_string b (pad ~left ~zero:(zero && numeric && not left) width body);
              go (!j + 1)
            end
          end
        end
        else (Buffer.add_char b fmt.[i]; go (i + 1))
    in
    go 0
  in
  pass ();
  while !args <> [] && !consumed && not !stop do consumed := false; pass () done;
  (Buffer.contents b, List.rev !errors)

