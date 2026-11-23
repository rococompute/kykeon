(* Frozen getopt from 6d66ddd; original bodies, no capture wrapper. *)
let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p
let drop k s = String.sub s k (String.length s - k)
type arg = No | Req | Opt

let getopt ?(stop_at_operand = false) ?numeric (spec : (string list * arg) list) args =
  let find_short c = List.find_opt (fun (names, _) -> List.mem (String.make 1 c) names) spec in
  let longs = List.concat_map (fun ((names, _) as s) -> List.filter_map (fun nm -> if String.length nm > 1 then Some (nm, s) else None) names) spec in
  let find_long name =
    match List.assoc_opt name longs with
    | Some s -> Ok s
    | None -> (
        match List.filter (fun (nm, _) -> starts_with name nm) longs with
        | [ (_, s) ] -> Ok s
        | [] -> Error ("unrecognized option '--" ^ name ^ "'")
        | (_, s) :: rest -> if List.for_all (fun (_, s') -> s' == s) rest then Ok s else Error ("option '--" ^ name ^ "' is ambiguous"))
  in
  let key (names, _) = List.hd names in
  let rec go opts ops = function
    | [] -> Ok (List.rev opts, List.rev ops)
    | "--" :: rest -> Ok (List.rev opts, List.rev_append ops rest)
    | a :: rest when starts_with "--" a -> (
        let body = drop 2 a in
        let name, value = match String.index_opt body '=' with Some i -> (String.sub body 0 i, Some (drop (i + 1) body)) | None -> (body, None) in
        match find_long name with
        | Error e -> Error e
        | Ok ((_, No) as s) -> if value <> None then Error ("option '--" ^ name ^ "' doesn't allow an argument") else go ((key s, None) :: opts) ops rest
        | Ok ((_, Opt) as s) -> go ((key s, value) :: opts) ops rest
        | Ok ((_, Req) as s) -> (
            match (value, rest) with
            | Some v, _ -> go ((key s, Some v) :: opts) ops rest
            | None, v :: rest -> go ((key s, Some v) :: opts) ops rest
            | None, [] -> Error ("option '--" ^ name ^ "' requires an argument")))
    | a :: rest when String.length a > 1 && a.[0] = '-' -> (
        (* -NUM, for head -5 or grep -3 *)
        match numeric with
        | Some nm when String.length a > 1 && String.for_all (function '0' .. '9' -> true | _ -> false) (drop 1 a) -> go ((nm, Some (drop 1 a)) :: opts) ops rest
        | _ ->
            let n = String.length a in
            let rec cluster i opts =
              if i >= n then go opts ops rest
              else
                match find_short a.[i] with
                | None -> Error (Printf.sprintf "invalid option -- '%c'" a.[i])
                | Some ((_, No) as s) -> cluster (i + 1) ((key s, None) :: opts)
                | Some ((_, Opt) as s) -> if i + 1 < n then go ((key s, Some (drop (i + 1) a)) :: opts) ops rest else go ((key s, None) :: opts) ops rest
                | Some ((_, Req) as s) -> (
                    if i + 1 < n then go ((key s, Some (drop (i + 1) a)) :: opts) ops rest
                    else match rest with v :: rest -> go ((key s, Some v) :: opts) ops rest | [] -> Error (Printf.sprintf "option requires an argument -- '%c'" a.[i]))
            in
            cluster 1 opts)
    | a :: rest -> if stop_at_operand then Ok (List.rev opts, List.rev_append ops (a :: rest)) else go opts (a :: ops) rest
  in
  go [] [] args
