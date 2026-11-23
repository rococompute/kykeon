(* Word/path policies frozen at 5f3e745; only runtime boundaries parameterized. *)
open Lwt.Infix
let starts_with=Cmd.starts_with
let display=Ocaml_words_reference.display
let to_pattern=Ocaml_words_reference.to_pattern
type node=File | Dir of (string*node)list
let glob_paths ~lookup ~entries pat =
  let absolute = pat <> "" && pat.[0] = '/' in
  let dir_only = Cmd.ends_with "/" pat in
  let comps = List.filter (( <> ) "") (String.split_on_char '/' pat) in
  let unescape s = let b = Buffer.create (String.length s) in let n = String.length s in let rec go i = if i < n then if s.[i] = '\\' && i + 1 < n then (Buffer.add_char b s.[i + 1]; go (i + 2)) else (Buffer.add_char b s.[i]; go (i + 1)) in go 0; Buffer.contents b in
  let node_at disp = lookup (if disp = "" then "." else disp) in
  let is_dir disp = match node_at disp with Some (Dir _) -> true | _ -> false in
  let join p name = if p = "" then name else if p = "/" then "/" ^ name else p ^ "/" ^ name in
  let rec go prefix = function
    | [] -> [ prefix ]
    | c :: rest ->
        if not (Glob.is_pattern c) then
          let disp = join prefix (unescape c) in
          if node_at disp = None || (rest <> [] && not (is_dir disp)) then [] else go disp rest
        else
          match node_at prefix with
          | Some (Dir _ as d) ->
              let names = List.map fst (entries d) in
              let hidden_ok = c.[0] = '.' || starts_with "\\." c in
              List.concat_map
                (fun name ->
                  if (name.[0] = '.' && not hidden_ok) || not (Glob.matches c name) then []
                  else let disp = join prefix name in if rest = [] then [ disp ] else if is_dir disp then go disp rest else [])
                names
          | _ -> []
  in
  let found = go (if absolute then "/" else "") comps in
  if dir_only then List.filter_map (fun p -> if is_dir p then Some (p ^ "/") else None) found else found

let marked ~variable ~command ~arithmetic ~environment ~split ~ifs w =
    let n = String.length w in
    let b = Buffer.create n in
    let had_unquoted = ref false and literal = ref false and quoted_at = ref false in
    let special c = c = '*' || c = '?' || c = '[' || c = '\\' in
    let add_value ~quoted v =
      String.iter
        (fun c ->
          if quoted then (if special c then Buffer.add_char b '\004'; Buffer.add_char b c)
          else if split && String.contains ifs c then Buffer.add_char b '\005'
          else if c = '\\' then (Buffer.add_char b '\004'; Buffer.add_char b c)
          else (if special c then Buffer.add_char b '\003'; Buffer.add_char b c))
        v
    in
    let rec go i =
      if i >= n then Lwt.return_unit
      else if w.[i] = '\001' && i + 1 < n then (
        let k = w.[i + 1] in
        let j = match String.index_from_opt w (i + 2) '\002' with Some j -> j | None -> n in
        let payload = String.sub w (i + 2) (max 0 (j - i - 2)) in
        let quoted = Char.lowercase_ascii k = k in
        if not quoted then had_unquoted := true else literal := true;
        (match Char.lowercase_ascii k with
        | 'v' ->
            if (payload = "@" || payload = "@}") && quoted && n = j + 1 && i = 0 then quoted_at := true;
            variable payload
        | 'c' -> command payload >|= fun s ->
            let rec trim k = if k > 0 && s.[k - 1] = '\n' then trim (k - 1) else k in
            String.sub s 0 (trim (String.length s))
        | 't' ->
            let cwd,env = environment () in
            let var k d = match List.assoc_opt k env with Some v -> v | None -> d in
            Lwt.return
              (match payload with
              | "" -> var "HOME" "/home/agent"
              | "+" -> cwd
              | "-" -> var "OLDPWD" "~-"
              | "agent" -> "/home/agent"
              | "root" -> "/root"
              | u -> "~" ^ u)
        | 'a' -> arithmetic payload
        | _ -> Lwt.return "")
        >>= fun v ->
        add_value ~quoted v;
        go (j + 1))
      else if w.[i] = '\003' && i + 1 < n then (Buffer.add_char b '\003'; Buffer.add_char b w.[i + 1]; literal := true; go (i + 2))
      else (literal := true; if special w.[i] then Buffer.add_char b '\004'; Buffer.add_char b w.[i]; go (i + 1))
    in
    go 0 >|= fun () -> (Buffer.contents b, !had_unquoted, !literal, !quoted_at)
let fields ~glob_paths ~glob ~split ~pattern ~positions ~ifs (s, had_unquoted, literal, quoted_at) =
    if quoted_at then positions
    else if pattern then [ to_pattern s ]
    else
      let fields =
        if had_unquoted && split then
          let ws_ifs = String.exists (fun c -> c = ' ' || c = '\t' || c = '\n') ifs in
          let parts = String.split_on_char '\005' s in
          let parts = if ws_ifs then List.filter (( <> ) "") parts else (match List.rev parts with "" :: r -> List.rev r | _ -> parts) in
          if parts = [] && literal then [ "" ] else parts
        else [ s ]
      in
      List.concat_map
        (fun f ->
          if glob && String.contains f '\003' then
            match glob_paths (to_pattern f) with [] -> [ display f ] | l -> l
          else [ display f ])
        fields
