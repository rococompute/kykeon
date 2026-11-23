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
type operations={
 getopt:string option->(string list*P.option_argument)list->string list->(((string*string option)list*string list),string)result;
 emit:P.channel->string->unit Lwt.t;read_path:string->(string,string)result Lwt.t;
 read_string:Vfs.node->string Lwt.t;stdin:unit->string Lwt.t;
 kind:Vfs.node->P.node_kind;resolve:string->Vfs.node*string;entries:Vfs.node->(string*Vfs.node)list;builtin:string->string;
 build:P.matching_options->string list->(matcher,string)result;options:P.configured_options->bool->opts;
 state:bool->bool->bool->bool->state;get:state->P.state_field->bool;set_error:state->bool->unit;set_name:opts->bool->unit;
 search:opts->state->matcher->string->bool->string->unit Lwt.t;
 piped:unit->bool;directory:Vfs.node->(string,Vfs.node)Hashtbl.t option;child:(string,Vfs.node)Hashtbl.t->string->Vfs.node option;
 lookup_root:string->Vfs.node option;dirname:string->string;set_selected:state->bool->unit;copy_quiet:opts->bool->opts;
}
let sum=function Ok value->P.Inl value|Error message->P.Inr message
let run_with ?(native=native) ops action=
 let rec loop=function
 |P.Command_done value->Lwt.return value
 |P.Command_invalid->assert false
 |P.Command_bind(first,next)->loop first >>=fun value->loop(next value)
 |P.Command_map(first,next)->let promise=loop first in promise >>=fun value->Lwt.catch(fun()->loop(next value))Lwt.fail
 |P.Command_apply body->Lwt.apply(fun()->loop(body()))()
 |P.Command_getopt(numeric,spec,args,next)->loop(next(sum(ops.getopt numeric spec args)))
 |P.Command_emit(channel,text)->ops.emit channel text >|=fun()->P.Result_unit
 |P.Command_read_path path->ops.read_path path >|=fun result->P.Result_read(sum result)
 |P.Command_read_string node->ops.read_string node >|=fun text->P.Result_read(P.Inl text)
 |P.Command_stdin->ops.stdin() >|=fun text->P.Result_read(P.Inl text)
 |P.Command_kind(node,next)->loop(next(ops.kind node))
 |P.Command_resolve(path,next)->let result=try Some(ops.resolve path)with Vfs.Err _->None in loop(next result)
 |P.Command_entries(node,next)->loop(next(ops.entries node))
 |P.Command_builtin(name,next)->loop(next(ops.builtin name))
 |P.Command_build(options,patterns,next)->loop(next(sum(ops.build options patterns)))
 |P.Command_options(options,with_name,next)->loop(next(ops.options options with_name))
 |P.Command_state(selected,group,first,errors,next)->loop(next(ops.state selected group first errors))
 |P.Command_get(state,field,next)->loop(next(ops.get state field))
 |P.Command_set_error(state,value,next)->ops.set_error state value;loop next
 |P.Command_set_name(options,value,next)->ops.set_name options value;loop next
 |P.Command_search(options,state,matcher,label,explicit,text)->ops.search options state matcher label explicit text >|=fun()->P.Result_unit
 |P.Command_piped next->loop(next(ops.piped()))
 |P.Command_directory(node,next)->loop(next(ops.directory node))
 |P.Command_child(table,name,next)->loop(next(ops.child table name))
 |P.Command_lookup_root(path,next)->loop(next(ops.lookup_root path))
 |P.Command_dirname(path,next)->loop(next(ops.dirname path))
 |P.Command_set_selected(state,value,next)->ops.set_selected state value;loop next
 |P.Command_copy_quiet(options,value,next)->loop(next(ops.copy_quiet options value))
 |phase->loop(P.step native phase)
 in loop action
let operations runtime ctx search={
 getopt=(fun numeric options args->Cmd.getopt ?numeric(spec options)args);
 emit=(function P.Stdout->ctx.Cmd.out|P.Stderr->ctx.err);read_path=runtime.Search_walk_adapter.read_path ctx;
 read_string=runtime.read_string;stdin=ctx.stdin;kind;resolve=(fun path->runtime.resolve ~cwd:ctx.cwd path);entries=Cmd.sorted_entries;builtin=Cmd.builtin_image;
 build;options=configured;state=(fun selected printed_group first_file errors->{selected;printed_group;first_file;errors});
 get=(fun state->function P.Selected->state.selected|P.Errors->state.errors);set_error=(fun state value->state.errors<-value);set_name=(fun options value->options.with_name<-value);
 search;piped=(fun()->ctx.piped);directory=(fun node->match node.Vfs.kind with Vfs.Dir table->Some table|_->None);child=Hashtbl.find_opt;
 lookup_root=(fun path->runtime.lookup ~cwd:"/"path);dirname=Filename.dirname;set_selected=(fun state value->state.selected<-value);copy_quiet=(fun options quiet->{options with quiet});
}
let grep_with_ops ?(native=native) ops args=run_with ~native ops(P.grep_start native args) >|=function P.Result_status status->status|_->assert false
let grep runtime ctx search args=grep_with_ops(operations runtime ctx search)args
let rg_with_ops ?(native=native) ops args=run_with ~native ops(P.rg_start native args) >|=function P.Result_status status->status|_->assert false
let rg runtime ctx search args=rg_with_ops(operations runtime ctx search)args
let search_file_with ~search_text ~format ~index ctx options state matcher ~label ~explicit text=
 let native={native with P.binary_index=index;integer_format=format}in
 let ops=operations Search_walk_adapter.runtime ctx(fun options state matcher label _ text->search_text ctx options state matcher ~label text)in
 let flags:P.binary_flags={b_text=options.binary_text;b_skip=options.binary_skip;b_quiet=options.quiet;b_count=options.count;b_files_with=options.files_with;b_files_without=options.files_without;b_binary_quiet=options.binary_quiet}in
 run_with ~native ops(P.binary_start native flags options state matcher label explicit text) >|=function P.Result_unit->()|_->assert false
