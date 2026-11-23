(* Native search records, primitive effects and exact Lwt action scopes. *)
open Lwt.Infix
module P=Search_command
type opts = {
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

type state = {
  mutable selected : bool; (* any line selected anywhere: exit 0 *)
  mutable printed_group : bool; (* for "--" separators across files *)
  mutable first_file : bool; (* rg --heading blank lines *)
  mutable errors : bool;
}

type matcher=Search_match_adapter.matcher
let configured (o:P.configured_options) with_name : opts={
 invert=o.q_invert;count=o.q_count;count_zero=o.q_count_zero;count_matches=o.q_count_matches;
 files_with=o.q_files_with;files_without=o.q_files_without;max_count=o.q_max_count;
 only=o.q_only;quiet=o.q_quiet;with_name;line_number=o.q_line_number;column=o.q_column;vimgrep=o.q_vimgrep;
 after=o.q_after;before=o.q_before;null=o.q_null;heading=o.q_heading;replace=o.q_replace;passthru=o.q_passthru;
 binary_text=o.q_binary_text;binary_skip=o.q_binary_skip;binary_quiet=o.q_binary_quiet
}
let native:P.command_intrinsics={
 option_native=(fun opts->{P.native_integer=int_of_string_opt;native_context=(fun key default->Cmd.int_value opts key ~default)});
 selection_native={P.native_glob=(fun slash icase pattern path->Glob.matches ~slash ~icase pattern path);native_basename=Filename.basename};
 first_character=(fun text->text.[0]);sort_types=List.sort compare;split_char=String.split_on_char;
 make_binary_cursor=(fun text->{P.binary_size=String.length text;binary_code=(fun position->Char.code text.[position])});
 binary_index=(fun text->String.index text '\000');integer_format=string_of_int;
}
let kind(node:Vfs.node)=match node.kind with Vfs.Dir _->P.Kind_directory|File _->P.Kind_file|Symlink _->P.Kind_symlink|Builtin name->P.Kind_builtin name|Chr _->P.Kind_other
let spec values=List.map(fun(names,arg)->names,match arg with P.Option_none->Cmd.No|P.Option_required->Cmd.Req|P.Option_optional->Cmd.Opt)values
let build options patterns=Search_match_adapter.build ~syntax:(match options.P.match_syntax with P.Match_bre->Regex.Bre|P.Match_ere->Regex.Ere|P.Match_rust->Regex.Rust)
 ~fixed:options.match_fixed ~icase:options.match_icase ~word:options.match_word ~line:options.match_line ~smart:options.match_smart patterns
type operations=(Vfs.node,matcher,opts,state,(string,Vfs.node)Hashtbl.t) P.operations
let run_with ?(native=native) ops action=P.run native ops action
let operations runtime ctx search={
 P.op_getopt=(fun numeric options args->Cmd.getopt ?numeric(spec options)args);
 P.op_emit=(function P.Stdout->ctx.Cmd.out|P.Stderr->ctx.err);P.op_read_path=runtime.Search_walk_adapter.read_path ctx;
 P.op_read_string=runtime.read_string;P.op_stdin=ctx.stdin;P.op_kind=kind;P.op_resolve=(fun path->runtime.resolve ~cwd:ctx.cwd path);P.op_resolve_error=(function Vfs.Err _->true|_->false);P.op_entries=Cmd.sorted_entries;P.op_builtin=Cmd.builtin_image;
 P.op_build=build;P.op_options=configured;P.op_state=(fun selected printed_group first_file errors->{selected;printed_group;first_file;errors});
 P.op_get=(fun state->function P.Selected->state.selected|P.Errors->state.errors);P.op_set_error=(fun state value->state.errors<-value);P.op_set_name=(fun options value->options.with_name<-value);
 P.op_search=search;P.op_piped=(fun()->ctx.piped);P.op_directory=(fun node->match node.Vfs.kind with Vfs.Dir table->Some table|_->None);P.op_child=Hashtbl.find_opt;
 P.op_lookup_root=(fun path->runtime.lookup ~cwd:"/"path);P.op_dirname=Filename.dirname;P.op_set_selected=(fun state value->state.selected<-value);P.op_copy_quiet=(fun options quiet->{options with quiet});
}
let grep_with_ops ?(native=native) ops args=P.grep native ops args
let grep runtime ctx search args=grep_with_ops(operations runtime ctx search)args
let rg_with_ops ?(native=native) ops args=P.rg native ops args
let rg runtime ctx search args=rg_with_ops(operations runtime ctx search)args
let search_file_with ~search_text ~format ~index ctx options state matcher ~label ~explicit text=
 let native={native with P.binary_index=index;integer_format=format}in
 let ops=operations Search_walk_adapter.runtime ctx(fun options state matcher label _ text->search_text ctx options state matcher ~label text)in
 let flags:P.binary_flags={b_text=options.binary_text;b_skip=options.binary_skip;b_quiet=options.quiet;b_count=options.count;b_files_with=options.files_with;b_files_without=options.files_without;b_binary_quiet=options.binary_quiet}in
 P.binary native ops flags options state matcher label explicit text
