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

let primitives : Command.primitives = {
  getopt = Cmd.getopt;
  no_argument = Cmd.No;
  required_argument = Cmd.Req;
  optional_argument = Cmd.Opt;
  build_matcher = Search_match_adapter.build;
  bre = Regex.Bre;
  ere = Regex.Ere;
  rust = Regex.Rust;
  glob = Glob.matches;
  int_value = Cmd.int_value;
}

let native = Command.native primitives

(* ---------- matching ---------- *)

type matcher = Search_match_adapter.matcher = { test : string -> bool; groups : string -> Re.Group.t list }
let word_ok = Search_match_adapter.word_ok
let spans = Search_match_adapter.spans
let build = Search_match_adapter.build
let expand_replacement = Search_match_adapter.expand_replacement
let replace_line = Search_match_adapter.replace_line

(* ---------- output ---------- *)

type opts = Search_command.opts

type state = Search_command.state

let search_text_with ~offsets ~format ~spans ~expand ~replace ctx (o : opts) (st : state) m ~label text =
  let module P = Search_output in
  let ls = Array.of_list (lines text) in
  let native : Re.Group.t P.output_intrinsics = {
    P.output_test = m.test; output_groups = m.groups; output_spans = spans m;
    output_expand = expand; output_replace = replace m;
    output_offsets = offsets; output_substring = String.sub; output_format = format;
    output_word = Fun.id; output_line = Array.get ls; output_line_count = Array.length ls;
    output_with_name = (fun () -> o.with_name)
  } in
  let options : P.output_options = {
    P.o_invert=o.invert; o_count=o.count; o_count_zero=o.count_zero; o_count_matches=o.count_matches;
    o_files_with=o.files_with; o_files_without=o.files_without; o_max_count=o.max_count;
    o_only=o.only; o_quiet=o.quiet; o_line_number=o.line_number; o_column=o.column; o_vimgrep=o.vimgrep;
    o_after=o.after; o_before=o.before; o_null=o.null; o_heading=o.heading; o_replace=o.replace; o_passthru=o.passthru
  } in
  let get = function P.Selected -> st.selected | P.Printed_group -> st.printed_group | P.First_file -> st.first_file in
  let set field value = match field with P.Selected -> st.selected <- value | P.Printed_group -> st.printed_group <- value | P.First_file -> st.first_file <- value in
  Search_output_adapter.run ~out:ctx.out ~get ~set native options label
let search_text = search_text_with ~offsets:(fun group -> Re.Group.offset group 0) ~format:string_of_int ~spans ~expand:expand_replacement ~replace:replace_line

let search_file_with = Command.search_file primitives native Search_walk_adapter.runtime
let search_file = search_file_with search_text string_of_int Command.binary_index

(* ---------- grep ---------- *)

let grep_spec = Search_options_adapter.spec Search_options.grep_spec

let grep_with runtime ctx args =
  Command.grep_command primitives native runtime ctx (search_file ctx) args

(* ---------- rg ---------- *)

let rg_types = Search_options.rg_types
let rg_spec = Search_options_adapter.spec Search_options.rg_spec

(* gitignore-style rules: (pattern, negated, dir_only, anchored) relative to a base dir *)
type rule = Search_select.rule = { pat : string; neg : bool; dir_only : bool; anchored : bool; base : string }
let parse_ignore = Search_select.parse_ignore
let ignore_verdict = Search_select_adapter.ignore_verdict

let rg_with runtime ctx args =
  Command.rg_command primitives native runtime ctx (search_file ctx) args

let grep = grep_with Search_walk_adapter.runtime
let rg = rg_with Search_walk_adapter.runtime
