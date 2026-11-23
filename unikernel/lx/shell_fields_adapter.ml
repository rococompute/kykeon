(* Runtime boundaries for Soma's word and pathname expansion policies. *)
open Lwt.Infix
module F = Shell_fields
let marked ~variable ~command ~arithmetic ~environment ~split ~ifs text =
  let rec step state =
    match F.marked_step state with
    | F.Marked_done value -> Lwt.return value
    | F.Marked_more next -> step next
    | F.Marked_variable (text, next) -> variable text >>= fun value -> step (next value)
    | F.Marked_command (text, next) -> command text >>= fun value -> step (next value)
    | F.Marked_arithmetic (text, next) -> arithmetic text >>= fun value -> step (next value)
    | F.Marked_environment next -> let cwd,env = environment () in step (next cwd env)
  in step (F.marked_start split ifs text)
let rec fields glob = function
  | F.Fields_done values -> values
  | F.Fields_glob (pattern, next) -> fields glob (next (glob pattern))
let paths ~lookup ~entries pattern =
  let rec perform = function
    | F.Path_done values -> values
    | F.Path_more next -> perform (F.path_step next)
    | F.Path_lookup (path, next) -> perform (next (lookup path))
    | F.Path_entries (node, next) -> perform (next (entries node))
    | F.Path_bad_name -> invalid_arg "index out of bounds"
  in perform (F.path_step (F.path_start pattern))
