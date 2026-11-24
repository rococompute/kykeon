(* grep and rg for the dummy shell, sharing one matcher and printer.

   grep follows GNU grep 3: BRE/ERE/fixed/-P patterns, -e/-f, -i -v -w -x,
   -c -l -L -o -q -s -m, -n -H -h -Z, -A/-B/-C/-NUM context with "--"
   separators, -r/-R with --include/--exclude/--exclude-dir, binary files,
   exit 0/1/2.

   rg follows ripgrep 14 writing to a pipe (how agents' tools run it): no
   heading and no line numbers unless -n/--heading/-p, filenames when
   searching more than one file; recursive by default, skipping hidden
   files, .ignore/.rgignore and (inside a git repository) .gitignore
   patterns, and binary files; -g globs, -t/-T types, --files, -r replace,
   --vimgrep/--column, -S smart case. *)

open Lwt.Infix
open Cmd
module W = Search_walk
module Command = Search_command_native
let _, (build, (word_ok, (spans, (expand_replacement, replace_line)))) =
  Search_match_native.commands Regex.Bre Regex.Ere Regex.Rust

let primitives = Search_root_runtime.command_primitives build

let native = Command.native primitives

(* ---------- matching ---------- *)

type matcher = Soma_owned_f6a306cb406f366db1f26476ce2da8670ac6adce723d5e5da8f76d5e62b1916a.t =
  { test : string -> bool; groups : string -> Re.Group.t list }

(* ---------- output ---------- *)

type opts = Search_command.opts

type state = Search_command.state

let search_text_with = Search_output_runtime.search_with_runtime
let search_text = search_text_with ~offsets:(fun group -> Re.Group.offset group 0) ~format:string_of_int ~spans ~expand:expand_replacement ~replace:replace_line

let search_file_with = Command.search_file primitives native Search_walk_runtime.native
let search_file = search_file_with search_text string_of_int Command.binary_index

(* ---------- grep ---------- *)

let grep_spec = Search_options_runtime.grep

let grep_with runtime ctx args =
  Command.grep_command primitives native runtime ctx (search_file ctx) args

(* ---------- rg ---------- *)

let rg_types = Search_options.rg_types
let rg_spec = Search_options_runtime.rg

(* gitignore-style rules: (pattern, negated, dir_only, anchored) relative to a base dir *)
type rule = Search_select.rule = { pat : string; neg : bool; dir_only : bool; anchored : bool; base : string }
let parse_ignore = Search_select.parse_ignore
let ignore_verdict = Search_select_native.ignore_verdict

let rg_with runtime ctx args =
  Command.rg_command primitives native runtime ctx (search_file ctx) args

let grep = grep_with Search_walk_runtime.native
let rg = rg_with Search_walk_runtime.native
