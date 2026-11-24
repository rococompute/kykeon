(* What a dummy-shell command implemented outside shell.ml sees, plus helpers
   they share: file access over the VFS, line splitting, and a GNU-style
   option parser. *)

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

let no_input = Cmd_helpers_adapter.no_input
let getenv ctx key = Cmd_helpers.getenv ctx.env key
let lines = Cmd_helpers_adapter.lines
let unlines = Cmd_helpers_adapter.unlines
let starts_with = Cmd_helpers_adapter.starts_with
let ends_with = Cmd_helpers_adapter.ends_with
let drop = Cmd_helpers_adapter.drop
let abs ctx path = Cmd_helpers_adapter.absolute ctx.cwd path

let strerror = Cmd_path.strerror string_of_int
let builtin_image = Cmd_path.builtin_image
let read_path ctx path = Cmd_path_factory.read_path ~cwd:ctx.cwd ~stdin:ctx.stdin path
let write_path ?append ctx path text = Cmd_path_factory.write_path ?append ~cwd:ctx.cwd path text

let join = Cmd_helpers_adapter.join
let sorted_entries = Cmd_helpers_adapter.sorted_entries
let is_binary = Cmd_helpers_adapter.is_binary

(* ---- options ----

   [getopt spec args] parses GNU style: -abc clusters, -nVALUE / -n VALUE,
   --long, --long=VALUE / --long VALUE, unique prefixes of long names, `--`,
   and options after operands (unless [~stop_at_operand]).  The spec lists
   (names, argument) where names are like "n" or "line-number".  The result
   is the options in order, by their first name, then the operands. *)

type arg = Cmd_getopt.arg = No | Req | Opt

let getopt = Cmd_getopt_adapter.run

let has = Cmd_helpers_adapter.has
let value = Cmd_helpers_adapter.value
let values = Cmd_helpers_adapter.values
let int_value = Cmd_helpers_adapter.int_value
let usage ctx name message code = Cmd_helpers_adapter.usage ctx.err name message code
