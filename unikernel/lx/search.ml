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
module Command = Search_command_adapter

(* ---------- matching ---------- *)

type matcher = Search_match_adapter.matcher = { test : string -> bool; groups : string -> Re.Group.t list }
let word_ok = Search_match_adapter.word_ok
let spans = Search_match_adapter.spans
let build = Search_match_adapter.build
let expand_replacement = Search_match_adapter.expand_replacement
let replace_line = Search_match_adapter.replace_line

(* ---------- output ---------- *)

type opts = Command.opts = {
  invert : bool;
  count : bool;
  count_zero : bool; (* -c prints files with no match (grep) *)
  count_matches : bool; (* rg --count-matches *)
  files_with : bool;
  files_without : bool;
  max_count : int option;
  only : bool;
  quiet : bool;
  mutable with_name : bool;
  line_number : bool;
  column : bool;
  vimgrep : bool;
  after : int;
  before : int;
  null : bool;
  heading : bool;
  replace : string option;
  passthru : bool;
  binary_text : bool; (* -a: search binary files as text *)
  binary_skip : bool; (* -I / rg's default: skip binary files *)
  binary_quiet : bool; (* rg: no "binary file matches" line *)
}

let configured (o : Search_options.configured_options) = {
  invert=o.q_invert;count=o.q_count;count_zero=o.q_count_zero;count_matches=o.q_count_matches;
  files_with=o.q_files_with;files_without=o.q_files_without;max_count=o.q_max_count;
  only=o.q_only;quiet=o.q_quiet;with_name=false;line_number=o.q_line_number;column=o.q_column;vimgrep=o.q_vimgrep;
  after=o.q_after;before=o.q_before;null=o.q_null;heading=o.q_heading;replace=o.q_replace;passthru=o.q_passthru;
  binary_text=o.q_binary_text;binary_skip=o.q_binary_skip;binary_quiet=o.q_binary_quiet
}

type state = Command.state = {
  mutable selected : bool; (* any line selected anywhere: exit 0 *)
  mutable printed_group : bool; (* for "--" separators across files *)
  mutable first_file : bool; (* rg --heading blank lines *)
  mutable errors : bool;
}

let search_text_with ~offsets ~format ~spans ~expand ~replace ctx (o : opts) st m ~label text =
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

let search_file_with ~search_text ~format ~index ctx o st m ~label ~explicit text =
  let module P = Search_output in
  match P.select_binary_plan (is_binary text) o.binary_text o.binary_skip explicit o.quiet o.count o.files_with o.files_without with
  | P.Binary_skip -> Lwt.return_unit
  | P.Binary_search -> search_text ctx o st m ~label text
  | P.Binary_probe ->
      let before = st.selected in
      st.selected <- false;
      search_text ctx { o with quiet = true } st m ~label text >>= fun () ->
      let hit = st.selected in
      st.selected <- P.binary_selection before hit;
      match P.finish_binary (fun () -> index text) format hit o.binary_quiet label with
      | P.Binary_silent -> Lwt.return_unit
      | P.Binary_stdout text -> ctx.out text
      | P.Binary_stderr text -> ctx.err text
let search_file = search_file_with ~search_text ~format:string_of_int ~index:(fun text -> String.index text '\000')

(* ---------- grep ---------- *)

let grep_spec = Search_options_adapter.spec Search_options.grep_spec

let grep_with runtime ctx args =
  Command.grep runtime ctx (fun o st matcher label explicit text -> search_file ctx o st matcher ~label ~explicit text) args

(* ---------- rg ---------- *)

let rg_types = Search_options.rg_types
let rg_spec = Search_options_adapter.spec Search_options.rg_spec

(* gitignore-style rules: (pattern, negated, dir_only, anchored) relative to a base dir *)
type rule = Search_select.rule = { pat : string; neg : bool; dir_only : bool; anchored : bool; base : string }
let parse_ignore = Search_select.parse_ignore
let ignore_verdict = Search_select_adapter.ignore_verdict

let rg_with runtime ctx args =
  Command.rg runtime ctx (fun o st matcher label explicit text -> search_file ctx o st matcher ~label ~explicit text) args

let grep = grep_with Search_walk_adapter.runtime
let rg = rg_with Search_walk_adapter.runtime
