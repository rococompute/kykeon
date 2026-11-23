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

type arg = Cmd_getopt.arg = No | Req | Opt

let getopt = Cmd_getopt_adapter.run

let has opts k = List.mem_assoc k opts

let value opts k = List.fold_left (fun acc (k', v) -> if k' = k then v else acc) None opts

let values opts k = List.filter_map (fun (k', v) -> if k' = k then v else None) opts

let int_value opts k ~default = match value opts k with Some v -> Option.value (int_of_string_opt (String.trim v)) ~default | None -> default

(* fail with the usual "NAME: message" and status *)
let usage ctx name msg rc = ctx.err (name ^ ": " ^ msg ^ "\n") >|= fun () -> rc
