(* Original parameter expansion at 788c128; test oracle only. The body is
   lifted without changing its policies; effects are supplied as callbacks. *)
open Lwt.Infix
exception Unbound of string
exception Exit_shell of int
exception Arith_error = Ocaml_arith_reference.Arith_error
module Glob = Ocaml_glob_reference
let drop k s = String.sub s k (String.length s - k)
let starts_with = Cmd.starts_with
let shell_quote = Ocaml_words_reference.shell_quote
let var_value ~get ~set ~nounset ~pos ~word ~pattern ~arith ~report_error spec =
    let l = String.length spec in
    let unbound name = if nounset && not (List.mem name [ "@"; "*"; "#"; "?"; "-"; "$"; "!"; "0" ]) then raise (Unbound name) in
    if l > 1 && spec.[0] = '#' && spec <> "#" && not (l > 1 && (spec.[1] = '#' || spec.[1] = '%')) then
      (* ${#NAME} *)
      let name = drop 1 spec in
      let name = if Cmd.ends_with "[@]" name || Cmd.ends_with "[*]" name then String.sub name 0 (String.length name - 3) else name in
      match get name with
      | Some v -> Lwt.return (string_of_int (String.length v))
      | None -> if name = "@" || name = "*" then Lwt.return (string_of_int (List.length pos)) else (unbound name; Lwt.return "0")
    else if l > 1 && spec.[0] = '!' then
      (* ${!NAME}: indirection *)
      match get (drop 1 spec) with Some target -> Lwt.return (Option.value (get target) ~default:"") | None -> Lwt.return ""
    else
      let name_end =
        if l = 0 then 0
        else match spec.[0] with
          | '0' .. '9' -> let k = ref 0 in while !k < l && spec.[!k] >= '0' && spec.[!k] <= '9' do incr k done; !k
          | '@' | '*' | '#' | '?' | '$' | '!' | '-' -> 1
          | _ -> let k = ref 0 in while !k < l && (match spec.[!k] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr k done; !k
      in
      let name, e =
        let base = String.sub spec 0 name_end in
        if name_end < l && spec.[name_end] = '[' then (match String.index_from_opt spec name_end ']' with Some k -> (base ^ String.sub spec name_end (k - name_end + 1), k + 1) | None -> (base, name_end)) else (base, name_end)
      in
      let op = String.sub spec e (l - e) in
      let v =
        match get name with
        | Some v -> Some v
        | None -> (
            (* NAME[0], NAME[@] and NAME[*] are NAME itself *)
            match String.index_opt name '[' with
            | Some k -> let idx = String.sub name (k + 1) (String.length name - k - 2) in if idx = "0" || idx = "@" || idx = "*" then get (String.sub name 0 k) else None
            | None -> None)
      in
      let has p = starts_with p op in
      let after k = drop k op in
      let str = Option.value v ~default:"" in
      let set_null = match v with Some s -> s <> "" | None -> false in
      if op = "" then (if v = None then unbound name; Lwt.return str)
      else if has ":-" then (if set_null then Lwt.return str else word (after 2))
      else if has ":=" then (if set_null then Lwt.return str else word (after 2) >|= fun w -> set name w; w)
      else if has ":+" then (if set_null then word (after 2) else Lwt.return "")
      else if has ":?" then (if set_null then Lwt.return str else word (after 2) >>= fun m -> report_error ("sh: " ^ name ^ ": " ^ (if m = "" then "parameter null or not set" else m) ^ "\n") >>= fun () -> Lwt.fail (Exit_shell 1))
      else if has ":" then begin
        (* ${v:offset} ${v:offset:length} *)
        let spec = after 1 in
        let off_s, len_s = match String.index_opt spec ':' with Some k -> (String.sub spec 0 k, Some (drop (k + 1) spec)) | None -> (spec, None) in
        let eval s = try arith s with Arith_error _ -> 0 in
        let items_mode = name = "@" || name = "*" in
        if items_mode then
          let items = pos in
          let off = eval off_s in
          let off = if off > 0 then off - 1 else max 0 (List.length items + off) in
          let rest = List.filteri (fun i _ -> i >= off) items in
          let rest = match len_s with Some ls -> let k = eval ls in List.filteri (fun i _ -> i < k) rest | None -> rest in
          Lwt.return (String.concat " " rest)
        else
          let len = String.length str in
          let off = eval off_s in
          let off = if off < 0 then max 0 (len + off) else min off len in
          let cnt = match len_s with Some ls -> let k = eval ls in if k < 0 then max 0 (len + k - off) else min k (len - off) | None -> len - off in
          Lwt.return (String.sub str off (max 0 cnt))
      end
      else if has "-" then (match v with Some s -> Lwt.return s | None -> word (after 1))
      else if has "=" then (match v with Some s -> Lwt.return s | None -> word (after 1) >|= fun w -> set name w; w)
      else if has "+" then (match v with Some _ -> word (after 1) | None -> Lwt.return "")
      else if has "?" then (match v with Some s -> Lwt.return s | None -> word (after 1) >>= fun m -> report_error ("sh: " ^ name ^ ": " ^ (if m = "" then "parameter not set" else m) ^ "\n") >>= fun () -> Lwt.fail (Exit_shell 1))
      else if has "##" then pattern (after 2) >|= fun p -> Glob.strip_prefix ~longest:true p str
      else if has "#" then pattern (after 1) >|= fun p -> Glob.strip_prefix ~longest:false p str
      else if has "%%" then pattern (after 2) >|= fun p -> Glob.strip_suffix ~longest:true p str
      else if has "%" then pattern (after 1) >|= fun p -> Glob.strip_suffix ~longest:false p str
      else if has "/" then begin
        (* ${v/pat/rep} ${v//pat/rep} ${v/#pat/rep} ${v/%pat/rep} *)
        let mode, body = if has "//" then (`All, after 2) else if has "/#" then (`Start, after 2) else if has "/%" then (`End, after 2) else (`First, after 1) in
        let rec split_at k = if k >= String.length body then (body, None) else if body.[k] = '\\' then split_at (k + 2) else if body.[k] = '/' then (String.sub body 0 k, Some (drop (k + 1) body)) else split_at (k + 1) in
        let pat_s, rep_s = split_at 0 in
        pattern pat_s >>= fun p ->
        (match rep_s with Some r -> word r | None -> Lwt.return "") >|= fun rep ->
        let n = String.length str in
        (* the longest match at position i, if any *)
        let match_at i = let rec go k = if k < i then None else if Glob.matches p (String.sub str i (k - i)) then Some k else go (k - 1) in go n in
        if p = "" then str
        else
          match mode with
          | `Start -> (match match_at 0 with Some k -> rep ^ drop k str | None -> str)
          | `End -> let rec go i = if i > n then str else if Glob.matches p (drop i str) then String.sub str 0 i ^ rep else go (i + 1) in go 0
          | `First | `All ->
              let b = Buffer.create n in
              let rec go i replaced =
                if i >= n then ()
                else if replaced && mode = `First then Buffer.add_string b (drop i str)
                else
                  match match_at i with
                  | Some k when k > i -> Buffer.add_string b rep; go k true
                  | _ -> Buffer.add_char b str.[i]; go (i + 1) replaced
              in
              go 0 false;
              Buffer.contents b
      end
      else if has "^^" then Lwt.return (String.uppercase_ascii str)
      else if has "^" then Lwt.return (String.capitalize_ascii str)
      else if has ",," then Lwt.return (String.lowercase_ascii str)
      else if has "," then Lwt.return (String.uncapitalize_ascii str)
      else if has "@Q" then Lwt.return (shell_quote str)
      else if String.contains name '[' then Lwt.return str
      else Lwt.return str
