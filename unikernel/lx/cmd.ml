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

let strerror = Cmd_path_adapter.strerror
let builtin_image = Cmd_path.builtin_image
let read_path ctx path = Cmd_path_adapter.read_path ~cwd:ctx.cwd ~stdin:ctx.stdin path
let write_path ?append ctx path text = Cmd_path_adapter.write_path ?append ~cwd:ctx.cwd path text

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
