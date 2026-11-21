(* What a dummy-shell command implemented outside shell.ml sees, plus helpers
   they share: file access over the VFS, line splitting, and a GNU-style
   option parser. *)

open Lwt.Infix

type ctx = {
  cwd : string;
  env : (string * string) list;
  out : string -> unit Lwt.t;
  err : string -> unit Lwt.t;
  stdin : unit -> string Lwt.t;
  piped : bool; (* stdin is a pipe, file or here-document rather than the terminal *)
  run : string list -> stdin:(unit -> string Lwt.t) -> out:(string -> unit Lwt.t) -> int Lwt.t;
      (* run another command in this shell (find -exec, xargs) *)
}

let no_input () = Lwt.return ""

let getenv ctx k = List.assoc_opt k ctx.env

let lines s =
  let l = String.split_on_char '\n' s in
  match List.rev l with "" :: r -> List.rev r | _ -> l

let unlines l = String.concat "" (List.map (fun x -> x ^ "\n") l)

let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p

let ends_with p s = let n = String.length s and k = String.length p in n >= k && String.sub s (n - k) k = p

let drop k s = String.sub s k (String.length s - k)

let abs ctx p = Vfs.normalize ~cwd:ctx.cwd p

(* errno text, as coreutils prints it *)
let strerror = function
  | 2 -> "No such file or directory" | 13 -> "Permission denied" | 17 -> "File exists" | 20 -> "Not a directory"
  | 21 -> "Is a directory" | 22 -> "Invalid argument" | 39 -> "Directory not empty" | 40 -> "Too many levels of symbolic links"
  | e -> "error " ^ string_of_int e

(* what reading /bin/NAME gives: there is no ELF, the shell runs NAME itself *)
let builtin_image name = "\127ELF\002\001\001\000kykeon builtin " ^ name ^ " (implemented by the dummy shell)\n"

let read_path ctx p =
  if p = "-" then ctx.stdin () >|= fun s -> Ok s
  else
    match Vfs.resolve ~cwd:ctx.cwd p with
    | { kind = Chr "null"; _ }, _ -> Lwt.return (Ok "")
    | { kind = Dir _; _ }, _ -> Lwt.return (Error "Is a directory")
    | { kind = Builtin name; _ }, _ -> Lwt.return (Ok (builtin_image name))
    | { kind = Chr _; _ }, _ -> Lwt.return (Ok "")
    | n, _ -> Vfs.read_string n >|= fun s -> Ok s
    | exception Vfs.Err e -> Lwt.return (Error (strerror e))

let write_path ?(append = false) ctx p data =
  match Vfs.resolve ~cwd:ctx.cwd p with
  | { kind = Chr _; _ }, _ -> Lwt.return (Ok ())
  | { kind = Dir _; _ }, _ -> Lwt.return (Error "Is a directory")
  | n, _ ->
      let pos = if append then Vfs.size n else 0 in
      (if append then Lwt.return_unit else Vfs.truncate n 0) >>= fun () ->
      Vfs.write_bytes n pos (Bytes.of_string data) 0 (String.length data) >|= fun _ -> Ok ()
  | exception Vfs.Err _ -> (
      match Vfs.parent ~cwd:ctx.cwd p with
      | dir, name -> Vfs.add dir name (Vfs.new_file data); Lwt.return (Ok ())
      | exception Vfs.Err _ -> Lwt.return (Error "No such file or directory"))

(* path for display: a directory operand joined with a name below it *)
let join dir name =
  if dir = "" then name else if dir = "/" then "/" ^ name else if ends_with "/" dir then dir ^ name else dir ^ "/" ^ name

let sorted_entries (n : Vfs.node) =
  match n.kind with Dir h -> List.sort (fun (a, _) (b, _) -> compare a b) (Hashtbl.fold (fun k v a -> (k, v) :: a) h []) | _ -> []

let is_binary s =
  let n = min (String.length s) 65536 in
  let rec go i = i < n && (s.[i] = '\000' || go (i + 1)) in
  go 0

(* ---- options ----

   [getopt spec args] parses GNU style: -abc clusters, -nVALUE / -n VALUE,
   --long, --long=VALUE / --long VALUE, unique prefixes of long names, `--`,
   and options after operands (unless [~stop_at_operand]).  The spec lists
   (names, argument) where names are like "n" or "line-number".  The result
   is the options in order, by their first name, then the operands. *)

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

let has opts k = List.mem_assoc k opts

let value opts k = List.fold_left (fun acc (k', v) -> if k' = k then v else acc) None opts

let values opts k = List.filter_map (fun (k', v) -> if k' = k then v else None) opts

let int_value opts k ~default = match value opts k with Some v -> Option.value (int_of_string_opt (String.trim v)) ~default | None -> default

(* fail with the usual "NAME: message" and status *)
let usage ctx name msg rc = ctx.err (name ^ ": " ^ msg ^ "\n") >|= fun () -> rc
