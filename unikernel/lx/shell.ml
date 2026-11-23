(* The dummy shell.  When the agent executes /bin/sh, /bin/bash, ls, cat ...
   the kernel runs this OCaml code in place of an ELF.  It scaffolds the
   interactions an agent has with a host: a POSIX/bash-style `sh -c`
   interpreter (quotes, $VARS and the ${VAR...} operators, $(( )), && || ;
   |, redirections, here-documents, if/while/for/case, functions with local
   and return, subshells, break/continue, set -euxo pipefail, [[ ]], trap
   EXIT), common file commands over the VFS, and Codex's `apply_patch`
   format.  The larger commands have their own modules: grep and rg
   (search.ml), sed (sed.ml), find and xargs (findx.ml), and the text
   utilities (textutil.ml).  test/cases.sh holds the expected behavior;
   `make -C unikernel test` runs it on the host.

   Commands it does not know go to [io.action], the asynchronous action
   hook.  By default that is [Stubs.run]: canned answers, recorded in
   /var/log/kykeon/stubs.log (see stubs.ml).  A unikernel can install a hook
   that forwards them to a host instead (to run in a real sandbox, or ask a
   human); the agent's process simply stays "running" until the answer
   arrives. *)

open Lwt.Infix

(* Vfs's node types, so patterns can name their fields *)
type data = Vfs.data = Disk of { off : int; size : int } | Mem of { mutable b : Bytes.t; mutable size : int }

type kind = Vfs.kind =
  | File of { mutable data : data }
  | Dir of (string, node) Hashtbl.t
  | Symlink of string
  | Chr of string
  | Builtin of string

and node = Vfs.node = { ino : int; mutable kind : kind; mutable mode : int; mutable mtime : float; mutable nlink : int }

module State = Shell_state
module Command = Shell_command
module Syntax = Shell_parser
module Words = Shell_words
module Scan = Shell_scan

type tok = string ref Syntax.token
type cmd = string ref Syntax.command
type andor = cmd list * (string * cmd list) list

type channel = { input : int -> string Lwt.t; output : string -> unit Lwt.t }

type io = {
  read : int -> int -> string Lwt.t;
  write : int -> string -> unit Lwt.t;
  mutable state : cmd State.shell_state;
  action : cwd:string -> string list -> stdin:(unit -> string Lwt.t) -> (int * string * string) option Lwt.t;
  mutable channels : (int * channel) list;
  mutable piped : bool;
  spawn : spawn option;
}

(* Running a real program from the guest's filesystem (an ELF such as jj):
   the kernel starts it as a child process.  [stdin] is None when the
   command's input is the shell's own (the child then inherits it, as a
   real shell's child would); its output streams to [out] and [err] as it
   is written.  The answer is None when argv.(0) is not such a program, and
   the command goes to [io.action] instead. *)
and spawn =
  cwd:string -> env:(string * string) list -> string list -> stdin:(unit -> string Lwt.t) option ->
  out:(string -> unit Lwt.t) -> err:(string -> unit Lwt.t) -> int option Lwt.t

let make_io ?spawn ~read ~write ~cwd ~env ~action () =
  { read; write; state = State.initial cwd env; action; channels = []; piped = false; spawn }

let channel_effects = {
  Shell_channel.writer=(fun (io:io) fd->io.write fd);reader=(fun (io:io) fd->io.read fd);
  default=(fun input output->{input;output});channels=(fun (io:io)->io.channels);
  input=(fun (channel:channel)->channel.input);output=(fun (channel:channel)->channel.output);
  call_read=(fun reader length->reader length);call_write=(fun writer text->writer text);
}
let channel io fd = Shell_channel.channel channel_effects io fd
let read_fd io fd n = Shell_channel.read channel_effects io fd n
let write_fd io fd s = Shell_channel.write channel_effects io fd s
let channel_setter = {
  Shell_channel.setter_channels=(fun (io:io)->io.channels);
  setter_remove=List.remove_assoc;
  setter_store=(fun (io:io) channels->io.channels<-channels);
}
let set_channel io fd value = Shell_channel.set channel_setter io fd value
let closed_channel = { input = (fun _ -> Lwt.return ""); output = (fun _ -> Lwt.return_unit) }

exception Exit_shell of int
exception Break of int
exception Continue of int
exception Return of int
exception Unbound of string (* set -u *)
exception Cmd_failed of int (* an expansion error: the command fails *)
exception Arith_error of string

let starts_with = Cmd.starts_with
let drop = Cmd.drop

let is_name = Words.is_name
let assign_parts word =
  match Words.assign_parts word with
  | None -> None
  | Some parts -> Some (parts.Words.assignment_name, parts.Words.assignment_append, parts.Words.assignment_value)
let is_assign = Words.is_assign

(* the shell's own parameters, then variables *)
let natural_index value =
  Shell_api.checked_index (fun () -> invalid_arg "negative shell index") value
let api_value_native = {
  Shell_api.result_kind=(function State.Value_found _->Shell_api.Found
    |State.Value_failure _->Shell_api.Failure|State.Value_invalid _->Shell_api.Invalid);
  found_value=(function State.Value_found value->value|_->assert false);
  result_message=(function State.Value_failure message|State.Value_invalid message->message|_->assert false);
}
let io_get io key =
  (* Retain the original match frame in bytecode through exception creation. *)
  Fun.id (Shell_api.state_value api_value_native failwith invalid_arg
    (State.value_get int_of_string_opt string_of_int Fun.id natural_index io.state key))

let set_var io name value = io.state <- State.set_var io.state name value
let unset_var io name = io.state <- State.unset_var io.state name
let make_local io name = io.state <- State.make_local io.state name
let assign_builtin io name args = io.state <- State.assign_builtin io.state name args

(* ---------- arithmetic: $(( )), (( )), let ---------- *)

let arith_tokens expr =
  let module A = Shell_arith in
  match A.tokenize int_of_string_opt expr with
  | A.Token_error message -> raise (Arith_error message)
  | A.Token_budget_exhausted -> raise (Arith_error "arithmetic token budget exhausted")
  | A.Tokenized tokens -> List.map (function
      | A.Arith_number value -> `N value
      | A.Arith_variable name -> `V name
      | A.Arith_operator op -> `O op) tokens

let arith ~get ~set expr =
  let module A = Shell_arith in
  let rec perform = function
    | A.Arith_done value -> value
    | A.Arith_failed message -> raise (Arith_error message)
    | A.Arith_read (name, continue) -> perform (continue (get name))
    | A.Arith_write (name, value, continue) -> set name value; perform continue
  in
  perform (A.evaluate int_of_string_opt string_of_int expr)

let arith_io io expr = arith ~get:(io_get io) ~set:(set_var io) expr

(* Interpret parameter-expansion effects; all operator decisions are Soma. *)
let parameter_value ~nounset ~pos ~get ~set ~word ~pattern ~arith ~report_error spec =
  let module E = Shell_expand in
  let checked_nat value =
    Shell_api.checked_index (fun () -> invalid_arg "shell expansion index") value in
  let rec perform = function
    | E.Parameter_done value -> Lwt.return value
    | E.Parameter_get (name, continue) -> perform (continue (get name))
    | E.Parameter_set (name, value, continue) -> set name value; perform continue
    | E.Parameter_word (text, continue) -> word text >>= fun value -> perform (continue value)
    | E.Parameter_pattern (text, continue) -> pattern text >>= fun value -> perform (continue value)
    | E.Parameter_arith (text, continue) ->
        let result = try Some (arith text) with Arith_error _ -> None in
        perform (continue result)
    | E.Parameter_unbound name -> raise (Unbound name)
    | E.Parameter_fatal (message, status) -> report_error message >>= fun () -> Lwt.fail (Exit_shell status)
  in
  perform (E.parameter_value string_of_int Fun.id checked_nat nounset pos spec)

(* ---------- words ----------

   The lexer keeps a word's expansions as markers, filled in when the
   command runs (so assignments, loops and $? see the current state):
     \001 K PAYLOAD \002   K = v/V variable spec, c/C command substitution
                           source, a/A arithmetic; lower case inside double
                           quotes, upper case unquoted (split, globbed)
     \003 X                X ('*' '?' '[') is an unquoted glob character
   Expansion adds, inside its buffer:
     \004 X                X is a quoted * ? [ or \ (a literal in patterns)
     \005                  a field separator from an unquoted expansion *)

let scanner_api_native = {
  Shell_scanner_api_adapter.length=String.length;paren=Scan.close_paren;brace=Scan.close_brace;
  dollar=Scan.scan_dollar;tilde=Scan.tilde_prefix;
  output=(fun result->result.Scan.dollar_output);view=(function
    |Scan.Dollar_literal text->Shell_scanner_api.Literal text
    |Scan.Dollar_marker(kind,payload)->Shell_scanner_api.Marker(kind,payload));
  next=(fun result->result.Scan.dollar_next);
  (* Separate occurrences retain native pooling and bytecode separation. *)
  message=(function Shell_scanner_api.Paren->"shell scanner index"
    |Shell_scanner_api.Brace->"shell scanner index"
    |Shell_scanner_api.Dollar->"shell dollar index"
    |Shell_scanner_api.Tilde->"shell tilde index");
}

(* index just past the ')' that closes the '(' at i, skipping quotes *)
let close_paren src i = Shell_scanner_api_adapter.close_paren scanner_api_native src i
let close_brace src i = Shell_scanner_api_adapter.close_brace scanner_api_native src i

(* $'...': ANSI-C quoting *)
let ansi_c = Words.ansi_c

(* a $... expansion at src.[i]: [mark] adds a marker (or [add] the plain
   text); returns the index after it *)
let scan_dollar src i ~quoted ~mark ~add =
  (* Preserve the original non-tail frame in bytecode. Native optimization
     still releases consumed input and the unused callback before emission. *)
  Fun.id (Shell_scanner_api_adapter.scan_dollar scanner_api_native src i ~quoted ~mark ~add)

(* a tilde-prefix at src.[i] = '~': the login name after it (often "")
   and where it ends, when it ends at a '/', the end of the word, or (in an
   assignment's value) a ':' *)
let tilde_prefix src i ~assignment =
  Shell_scanner_api_adapter.tilde_prefix scanner_api_native src i ~assignment

(* the word so far is NAME= or NAME=...: (tilde-prefixes follow its = and :) *)
let in_assignment = Words.in_assignment

(* text as one word, encoded like the lexer encodes words: for the
   operands of ${v:-word}, ${v#pattern} ... *)
let encode src =
  (* The original match keeps its source frame through the error leaf. *)
  Fun.id (Shell_api.encoded (fun () -> invalid_arg "shell word encoding budget exhausted")
    (Shell_encode.encode src))

(* the plain text of an expanded word, and its glob pattern *)
let display = Words.display
let to_pattern = Words.to_pattern

(* pathname expansion; [pat] uses \ for literal characters *)
let glob_paths cwd pattern =
  Shell_fields_adapter.paths pattern
    ~lookup:(fun path -> match Vfs.lookup ~cwd (if path = "" then "." else path) with
      | None -> None
      | Some ({kind=Dir _;_} as node) -> Some (Shell_fields.Path_directory node)
      | Some _ -> Some Shell_fields.Path_file)
    ~entries:(fun node -> List.map fst (Cmd.sorted_entries node))

(* Compiler output from soma/shell_catalog.soma/.exp, rendered by
   soma/render-shell-catalog.py; edit Source, not these expressions. Keeping
   their static initializers here preserves Shell string pools and list cells. *)
(* BEGIN SOMA GENERATED SHELL CATALOG: builtins *)
let builtins =
  "sh" :: ("bash" :: ("dash" :: ("zsh" :: ("echo" :: ("printf" :: ("cat" :: ("ls" :: ("pwd" :: ("mkdir" :: ("rm" :: ("rmdir" :: ("touch" :: ("true" :: ("false" :: ("test" :: ("[" :: ("head" :: ("tail" :: ("wc" :: ("grep" :: ("egrep" :: ("fgrep" :: ("rg" :: ("sed" :: ("nl" :: ("find" :: ("cp" :: ("mv" :: ("which" :: ("env" :: ("printenv" :: ("uname" :: ("whoami" :: ("id" :: ("date" :: ("sleep" :: ("basename" :: ("dirname" :: ("apply_patch" :: ("applypatch" :: ("git" :: ("tee" :: ("sort" :: ("uniq" :: ("stat" :: ("realpath" :: ("readlink" :: ("chmod" :: ("ln" :: ("xargs" :: ("tr" :: ("cut" :: ("seq" :: ("yes" :: ("hostname" :: ("file" :: ("diff" :: ("cmp" :: ("mktemp" :: ("md5sum" :: ("sha1sum" :: ("sha224sum" :: ("sha256sum" :: ("sha384sum" :: ("sha512sum" :: ("b2sum" :: ("tac" :: ("rev" :: ("paste" :: ("comm" :: ("nproc" :: ("timeout" :: ("expr" :: ("pantheon-inbox" :: []))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))
(* END SOMA GENERATED SHELL CATALOG: builtins *)

(* names `type` and `command -v` report as shell builtins *)
(* BEGIN SOMA GENERATED SHELL CATALOG: shell_builtins *)
let shell_builtins =
  "cd" :: ("echo" :: ("printf" :: ("read" :: ("set" :: ("export" :: ("unset" :: ("source" :: ("." :: ("eval" :: ("exec" :: ("exit" :: ("return" :: ("shift" :: ("test" :: ("[" :: ("true" :: ("false" :: ("pwd" :: ("type" :: ("command" :: ("builtin" :: ("let" :: ("local" :: ("declare" :: ("typeset" :: ("readonly" :: ("trap" :: ("wait" :: ("alias" :: ("unalias" :: ("hash" :: ("ulimit" :: ("umask" :: ("break" :: ("continue" :: (":" :: ("shopt" :: ("times" :: ("jobs" :: ("compgen" :: []))))))))))))))))))))))))))))))))))))))))
(* END SOMA GENERATED SHELL CATALOG: shell_builtins *)

(* ---------- output plumbing for one command ---------- *)

type out = { o : string -> unit Lwt.t; e : string -> unit Lwt.t }

let lines = Cmd.lines
let unlines = Cmd.unlines

let abs io p = Vfs.normalize ~cwd:io.state.State.state_cwd p

let path_io_native = {
 (* Original literal occurrences stay in this compilation unit so native and
    bytecode result/string sharing with closed_channel remains unchanged. *)
 Shell_path_io_adapter.literals={Shell_path_io_adapter.null_content=Ok "";empty_content=Ok "";directory_content=Error "Is a directory"};
 cwd=(fun (io:io)->io.state.State.state_cwd);
 resolve=(fun cwd path->fst(Vfs.resolve ~cwd path));classify=(function Vfs.Err code->Some code|_->None);
 kind=(fun node->match node.Vfs.kind with Vfs.Dir _->Shell_path_io.Directory|Vfs.Builtin name->Shell_path_io.Builtin name|Vfs.Chr name->Shell_path_io.Character name|_->Shell_path_io.Other);
 image=Cmd.builtin_image;strerror=Cmd.strerror;read_string=Vfs.read_string;
 size=Vfs.size;truncate=Vfs.truncate;length=String.length;bytes=Bytes.of_string;write_bytes=Vfs.write_bytes;
 parent=(fun cwd path->Vfs.parent ~cwd path);new_file=(fun data->Vfs.new_file data);add=Vfs.add;
 input=(fun source->source());stdout=(fun (output:out)text->output.o text);first=(fun text->text.[0]);filter=List.filter;
}
let read_path io p = Shell_path_io_adapter.read path_io_native io p
let write_path ?(append=false) io p data = Shell_path_io_adapter.write path_io_native ~append io p data

let opt_flags = Shell_output.opt_flags
let has fl c = List.mem c fl
let echo_escapes = Shell_output_adapter.echo_escapes

(* quoting as bash's printf %q and set -x write it *)
let shell_quote = Words.shell_quote
let backslash_quote = Words.backslash_quote


(* Canonical data stays in this compilation unit: environment keys and the
   public builtin-name strings keep the aliases existing callers can observe. *)
let scope_canonical : Shell_scope.canonical = {
  local_name="local";local_error="sh: local: can only be used in a function\n";
  path_key="PATH";home_key="HOME";oldpwd_lookup="OLDPWD";oldpwd_store="OLDPWD";pwd_key="PWD";
  default_path="/usr/bin:/bin";root_path="/";dot_path=".";source_missing_suffix=": filename argument required\n";line_end="\n";zero_end="\000";zero_flag="-0";
}
let scope_native : Shell_scope.intrinsics = {
  native_keep=Sys.opaque_identity;native_byte=String.get;native_contains=String.contains;native_split=String.split_on_char;native_assign=is_assign;
  native_assignment=(fun text->match assign_parts text with None->None|Some(key,append,value)->
    Some{Shell_scope.assignment_name=key;assignment_append=append;assignment_value=value});
  native_quote=shell_quote;native_unlines=unlines;native_sort=List.sort compare;
}
let scope_environment_effects io out run_command : Shell_scope.Environment.effects = {
  Shell_scope.Environment.native=scope_native;canonical=scope_canonical;
  environment=(fun()->io.state.State.state_env);locals_empty=(fun()->io.state.State.state_locals=[]);
  assign=(assign_builtin io);set_arguments=(fun args->io.state<-State.set_arguments io.state args);
  put_environment=(fun values->io.state<-State.with_env io.state values);
  stdout=(fun text->out.o text);stderr=(fun text->out.e text);command=run_command;
}

let scope_path_effects io : Vfs.node Shell_scope.path_effects = {
  path_native=scope_native;path_canonical=scope_canonical;
  path_environment=(fun()->io.state.State.state_env);cwd=(fun()->io.state.State.state_cwd);
  lookup=(fun cwd path->Vfs.lookup ~cwd path);
}
let scope_source_effects io out run_source : Vfs.node Shell_scope_adapter.source_effects = {
  paths=scope_path_effects io;read=(read_path io);positions=(fun()->io.state.State.state_pos);
  put_positions=(fun values->io.state<-State.with_pos io.state values);script=run_source;
  returned=(function Return status->Some status|_->None);report=(fun text->out.e text);
}

(* printf FORMAT ARGS: the format is reused while arguments remain *)
let printf_format = Shell_output_adapter.printf_format

(* test / [ / [[ : args are (text, pattern) pairs *)
let test_eval_with ~native_map ~effects_map io ~dbl args =
  let module P = Shell_predicates in
  let native : (Vfs.node, Regex.t, Re.Group.t) P.test_intrinsics = {
    P.expression_native=Shell_predicates_adapter.expr_native;
    node_kind=(fun node -> match node.Vfs.kind with
      | File _ -> P.Predicate_file | Builtin _ -> P.Predicate_builtin | Dir _ -> P.Predicate_directory
      | Symlink _ -> P.Predicate_symlink | Chr _ -> P.Predicate_character);
    node_size=Vfs.size;node_mode=(fun node -> node.Vfs.mode);
    node_time_newer=(fun a b -> a.Vfs.mtime > b.Vfs.mtime);
    node_time_older=(fun a b -> a.Vfs.mtime < b.Vfs.mtime);node_same=(==);
  } in
  let effects : (Vfs.node,Regex.t,Re.Group.t) Shell_predicates_adapter.test_effects = {
    lookup=(fun follow path -> Vfs.lookup ~follow ~cwd:io.state.State.state_cwd path);
    variable=(fun name -> io_get io name <> None);
    option_flag=(function P.Predicate_errexit -> io.state.State.state_errexit
      | P.Predicate_nounset -> io.state.State.state_nounset | P.Predicate_xtrace -> io.state.State.state_xtrace
      | P.Predicate_pipefail -> io.state.State.state_pipefail);
    arithmetic=(fun text -> try arith_io io text with Arith_error message -> raise (Failure message));
    clear_rematch=(fun () -> io.state <- State.with_env io.state (List.filter P.keep_rematch_binding io.state.State.state_env));
    compile=(Regex.compile Regex.Ere);execute=(fun regex text -> Regex.exec regex text);
    group_count=(fun regex -> regex.Regex.groups);group=Re.Group.get;set=(set_var io);
  } in Shell_predicates_adapter.test_eval_with (native_map native) (effects_map effects) ~dbl args

let test_eval = test_eval_with ~native_map:Fun.id ~effects_map:Fun.id

(* expr ARGS: GNU expr's grammar *)
let expr_eval = Shell_predicates_adapter.expr_eval

(* ---------- apply_patch (Codex patch format) ---------- *)

let patch_effects io out stdin =
  {
    Shell_patch_adapter.strings=Shell_patch_adapter.native_strings;absolute=(abs io);dirname=Filename.dirname;mkdir=(fun path -> ignore (Vfs.mkdir_p path));
    parent=(fun path -> Vfs.parent ~cwd:io.state.State.state_cwd path);is_vfs_error=(function Vfs.Err _ -> true | _ -> false);
    remove=(fun directory name -> Hashtbl.remove (Vfs.entries directory) name);
    read=(read_path io);write=(write_path io);array=Array.of_list;values=Array.to_list;length=Array.length;get=Array.get;slice=Array.sub;
    stdout=(fun text -> out.o text);stderr=(fun text -> out.e text);stdin;
  }

let apply_patch io text out = Shell_patch_adapter.apply (patch_effects io out Cmd.no_input) text

(* ---------- file commands that stay here ---------- *)

let perm_bits (n : Vfs.node) = Shell_permissions.perm_bits n.mode

(* Public mode application retains the original synchronous API. *)
let mode_effects = {
  Shell_chmod_adapter.integer=int_of_string_opt;split=String.split_on_char;length=String.length;get=String.get;drop;
  read=(fun (node:Vfs.node)->node.mode);put=(fun (node:Vfs.node) value->node.mode<-value);
  directory=(fun (node:Vfs.node)->match node.kind with Dir _->true|_->false);fold=String.fold_left;
}
let apply_mode spec node = Shell_chmod_adapter.apply_mode mode_effects spec node

let copy_effects = {
  Shell_transfer_adapter.view=(fun (node:Vfs.node) -> match node.kind with
    | Dir table -> Shell_transfer.Clone_directory table
    | File {data=Vfs.Mem{b;size}} -> Shell_transfer.Clone_memory(b,size)
    | File {data=(Vfs.Disk _ as data)} -> Shell_transfer.Clone_disk data
    | kind -> Shell_transfer.Clone_other kind);
  table_size=Hashtbl.length;create_table=Hashtbl.create;iter=Hashtbl.iter;replace=Hashtbl.replace;
  mode=(fun (node:Vfs.node) -> node.mode);subbytes=(fun bytes size -> Bytes.sub bytes 0 size);
  make_directory=(fun table mode -> Vfs.mk (Dir table) mode);
  make_memory=(fun bytes size mode -> Vfs.mk (File{data=Vfs.Mem{b=bytes;size}}) mode);
  make_disk=(fun data mode -> Vfs.mk (File{data}) mode);make_other=Vfs.mk;
  get_mtime=(fun (node:Vfs.node) -> node.mtime);put_mtime=(fun (node:Vfs.node) value -> node.mtime<-value);
}
let copy_node node = Shell_transfer_adapter.copy copy_effects node

(* Canonical path keeps the public missing-component threshold. *)
let path_core io = {
  Shell_paths_adapter.strings=Shell_paths_adapter.native_strings;
  normalize=(fun path -> Vfs.normalize ~cwd:io.state.State.state_cwd path);
  resolve_root=(fun path -> snd(Vfs.resolve ~cwd:"/" path));
  is_vfs_error=(function Vfs.Err _ -> true | _ -> false);
}
let canonical io ~missing path = Shell_paths_adapter.canonical (path_core io) ~missing path
let relative_to ~base path = Shell_paths_adapter.relative ~base path

(* ---------- commands ---------- *)

(* stdin sources that `read` consumes a line at a time (a while loop's
   input), keyed by the closure itself *)
let consumable : ((unit -> string Lwt.t) * string option ref) list ref = ref []

(* Keep the returned literal in Shell's native constant pool, shared with
   closed_channel just as the original prompt-input branch. *)
let runtime_input_empty timer=Lwt.map(fun()->"")timer
let runtime_external_native = {
 Shell_runtime_adapter.piped=(fun (io:io)->io.piped);
 wrap=(Shell_runtime_adapter.prompt_input Mirage_sleep.ns runtime_input_empty);
 spawn=(fun (io:io)->io.spawn);error=(fun output->output.e);output=(fun output->output.o);
 environment=(fun (io:io)->io.state.State.state_env);cwd=(fun (io:io)->io.state.State.state_cwd);
 invoke_spawn=(fun hook cwd env args stdin out err->hook ~cwd ~env args ~stdin ~out ~err);
 action=(fun (io:io)->io.action);invoke_action=(fun hook cwd args stdin->hook ~cwd args ~stdin);
 write=(fun writer text->writer text);head=List.hd;
}

let runtime_exit_view=function
 |Exit_shell status->Shell_runtime.Exit_requested status|Return status->Shell_runtime.Exit_returned status
 |Break depth->Shell_runtime.Exit_break depth|Continue depth->Shell_runtime.Exit_continue depth
 |error->Shell_runtime.Exit_other error
let script_exit f=Shell_runtime_adapter.script_exit runtime_exit_view f
let runtime_scope_native={
 Shell_runtime_adapter.scope_state=(fun (io:io)->io.state);scope_channels=(fun (io:io)->io.channels);scope_piped=(fun (io:io)->io.piped);
 scope_combine=State.restore_scope;scope_put_state=(fun (io:io)value->io.state<-value);
 scope_put_channels=(fun (io:io)value->io.channels<-value);scope_put_piped=(fun (io:io)value->io.piped<-value);
}
let subshell io f=Shell_runtime_adapter.subshell_with runtime_scope_native script_exit io f
let runtime_top_native={
 Shell_runtime_adapter.top_env=(fun (io:io)->io.state.State.state_env);
 top_remove=(fun name env->Shell_launch.remove_binding name env []);
 top_cwd=(fun (io:io)->io.state.State.state_cwd);top_state=(fun (io:io)->io.state);
 top_with_env=State.with_env;top_put=(fun (io:io)state->io.state<-state);
 top_buffer=Buffer.create;top_append=Buffer.add_string;top_contents=Buffer.contents;
 top_read=read_fd;top_write=write_fd;top_output=(fun io->{o=write_fd io 1;e=write_fd io 2});top_stringify=Printexc.to_string;
}

(* Images that ship jj (/usr/bin/jj) have no git. The answer names the jj
   command for the git subcommand the agent ran, so it can switch at once. *)
let jj_for_git = Shell_git.jj_for_git

(* how Grok Build's bash tool wrapper begins *)
let grok_wrapper = "IFS= builtin read -r -d '' __grok_user_cmd <&5;"

(* Lexing and parsing are explicit boundaries for the Soma migration.
   Heredoc slots remain shared with the executor. *)
let lex src =
  (* Keep initial slot contents in Shell's literal pool, as with the original
     ref "" occurrences; native and bytecode pooling differ across helpers. *)
  Shell_lexical_adapter.lex ~empty_reference:(fun () -> ref "") src

let parse_tokens toks =
  (* Bytecode retains the caller while the successful option is materialized. *)
  Fun.id (Shell_api.parsed (Syntax.parse toks))

let command_name_native = {
  Shell_command_envelope_adapter.contains=(fun name->String.contains name '/');
  cwd=(fun (io:io)->io.state.State.state_cwd);lookup=(fun cwd name->Vfs.lookup ~cwd name);
  builtin=(fun node->match node.kind with Builtin name->Some name|_->None);basename=Filename.basename;
}
let command_context_native = {
  Shell_command_envelope.piped=(fun (io:io)->io.piped);error=(fun (out:out)->out.e);output=(fun (out:out)->out.o);
  environment=(fun (io:io)->io.state.State.state_env);directory=(fun (io:io)->io.state.State.state_cwd);
  make=(fun cwd env out err stdin piped run->{Cmd.cwd;env;out;err;stdin;piped;run});
  pair=(fun o e->{o;e});bound_error=(fun (_,out)->out.e);owner=fst;
}

(* Native scalar and literal representations for the checked command policy. *)
let clock_texts () = {
  Shell_clock.sysname="Linux";nodename="mirage";release="6.8.0-mirage";version="#1 SMP";machine="aarch64";operating="GNU/Linux";
  user="agent";identifier="1000";identity="uid=1000(agent) gid=1000(agent) groups=1000(agent)";
  whoami_line="agent\n";hostname_line="mirage\n";nproc_line="1\n";timeout_missing="timeout: missing operand\n";newline="\n";
}
let sleep_clock_effects = {
  Shell_clock_adapter.fold=List.fold_left;length=String.length;last=String.get;substring=String.sub;parse=float_of_string;zero=(fun () -> 0.);
  constant=(function Shell_clock.Seconds -> 1. | Shell_clock.Minutes -> 60. | Shell_clock.Hours -> 3600. | Shell_clock.Days -> 86400. | Shell_clock.Nanoseconds -> 1e9);
  multiply=(fun a b -> a *. b);add=(fun a b -> a +. b);
}

(* Original literal sites and scalar/string/list operations for nl/yes. *)
let lines_literals () = {
  Shell_lines.default_word="y";word_separator=" ";yes_newline="\n";number_separator="";yes_separator="";error_prefix="nl: ";error_newline="\n";
}
let lines_text_effects = {
  Shell_lines_adapter.concat=String.concat;append=( ^ );lines=Cmd.lines;mapi=List.mapi;init=List.init;
  render=(fun index text -> Printf.sprintf "%6d\t%s\n" index text);
}

let rec command io (argv : string list) ~(stdin : unit -> string Lwt.t) (out : out) : int Lwt.t =
  let fail ?(rc = 1) m = out.e m >|= fun () -> rc in
  let ctx () = Shell_command_envelope_adapter.context command_context_native
    (fun io argv stdin out->command io argv ~stdin out)io stdin out in
  let path_lookup name = Shell_scope.path_lookup (scope_path_effects io) name
  in
  match Shell_command_envelope_adapter.enter command_name_native io argv with
  | Shell_command_envelope.Empty -> Lwt.return 0
  | Shell_command_envelope.Selected(name,args) -> (
      match Command.classify (fun () -> path_lookup "jj" <> None) name args with
      | Command.Builtin_true -> Lwt.return 0
      | Command.Builtin_false -> Lwt.return 1
      | Command.Builtin_builtin -> command io args ~stdin out
      (* images that ship jj (/usr/bin/jj) have no git: point agents at jj *)
      | Command.Builtin_git -> fail (jj_for_git args)
      (* the agent's side of its Pantheon node (lx/pinbox.ml) *)
      | Command.Builtin_pantheon_inbox -> Pinbox.run (ctx ()) args
      | Command.Builtin_eval -> run_script io (String.concat " " args) ~stdin out
      | Command.Builtin_source ->
          let module P=Shell_scope in
          let effects=scope_source_effects io out (fun text->run_script io text ~stdin out)in
          let run=Shell_scope_adapter.source_runner effects in
          let initial=Shell_scope_adapter.source_prepare effects(P.source_start effects.paths.path_native effects.paths.path_canonical name args)in
          (match initial with
          |P.Source_read(path,next)->
             let canonical=effects.paths.path_canonical and report=effects.report and read=effects.read in
             (* The old >>= prepares its right-hand callback before the read. *)
             let callback=Shell_scope_adapter.source_callback canonical report run next in
             let promise=read path in
             Lwt.bind promise callback
          |P.Source_report problem->
             let canonical=effects.paths.path_canonical and report=effects.report in
             let text,status=P.source_report canonical problem in
             Shell_scope_adapter.source_output report text status
          |other->run other)
      | Command.Builtin_unset -> io.state <- State.unset_builtin io.state args; Lwt.return 0
      | Command.Builtin_export ->
          let module P=Shell_scope in
          let effects=P.scoped_effects(scope_environment_effects io out (fun args->command io args ~stdin out))in
          let initial=P.export_prepare effects(P.export_start effects.P.Scoped.native effects.P.Scoped.canonical name args)in
          (match initial with
          |P.Scope_output(which,text,status)->let write=match which with P.Scope_stdout->effects.P.Scoped.stdout|P.Scope_stderr->effects.P.Scoped.stderr in P.output write text status
          |other->Fun.id(P.run_scoped effects other))
      | Command.Builtin_set ->
          Fun.id(Shell_scope.set (scope_environment_effects io out (fun args->command io args ~stdin out)) args)
      | Command.Builtin_shift ->
          let state, result = State.shift_positions int_of_string_opt Fun.id io.state args in
          io.state <- state; Lwt.return result
      | Command.Builtin_exit -> Lwt.fail (Exit_shell (State.exit_status int_of_string_opt io.state.State.state_status args))
      | Command.Builtin_return -> Lwt.fail (Return (State.exit_status int_of_string_opt io.state.State.state_status args))
      | Command.Builtin_break -> Lwt.fail (Break (State.loop_levels int_of_string_opt args))
      | Command.Builtin_continue -> Lwt.fail (Continue (State.loop_levels int_of_string_opt args))
      | Command.Builtin_read ->
          let effects = {
            Shell_read_adapter.strings=Shell_read_adapter.native_strings;
            consumable=(fun () -> List.assq_opt stdin !consumable);get_cache=(fun state -> !state);put_cache=(fun state value -> state:=value);stdin;
            buffer=Buffer.create;iter=String.iter;append=Buffer.add_char;contents=Buffer.contents;
            environment=(fun () -> io.state.State.state_env);set=(set_var io);
          } in Shell_read_adapter.run effects args
      | (Command.Builtin_double_test | Command.Builtin_test | Command.Builtin_arithmetic | Command.Builtin_let | Command.Builtin_expr as checked) ->
          let operation = match checked with
            | Command.Builtin_test -> Shell_checks.Check_test | Command.Builtin_double_test -> Shell_checks.Check_double
            | Command.Builtin_arithmetic -> Shell_checks.Check_arithmetic | Command.Builtin_let -> Shell_checks.Check_let
            | _ -> Shell_checks.Check_expr in
          Shell_checks_adapter.run {
            reverse=List.rev;pairs=List.map;test=(fun dbl args->test_eval io ~dbl args);expression=expr_eval;
            join=String.concat;arithmetic=(arith_io io);fold=List.fold_left;
            arithmetic_error=(function Arith_error message->Some message|_->None);output=out;
            stdout=(fun (output:out)text->output.o text);stderr=(fun (output:out)text->output.e text);
          } operation name args
      | Command.Builtin_trap -> io.state <- State.trap io.state args; Lwt.return 0
      | Command.Builtin_compgen ->
          (* Completion lists, including compgen -e for exported variables. *)
          Shell_compgen_adapter.run {
            dash=(fun arg -> arg <> "" && arg.[0] = '-');
            environment=(fun () -> List.map fst io.state.State.state_env);
            functions=(fun () -> List.map fst io.state.State.state_funcs);
            shell=shell_builtins;builtins;
            append=List.append;concat_map=List.concat_map;filter=List.filter;starts_with;
            sort=List.sort_uniq compare;render=unlines;write=out.o;
          } args
      | Command.Builtin_shopt ->
          (* shell state this interpreter does not keep *)
          Lwt.return 0
      | Command.Builtin_sh ->
          let effects = {
            Shell_launch_adapter.strings=Shell_launch_adapter.native_strings;wrapper=grok_wrapper;stdin=(fun (stdin,_) -> stdin());read=(read_path io);
            subshell=(subshell io);script_exit;
            empty_input=(fun (_,out) -> (Cmd.no_input,out));merged_output=(fun (stdin,out) -> (stdin,{o=out.o;e=out.o}));
            run_script=(fun source (stdin,out) -> run_script io source ~stdin out);
            arg0=(fun value -> io.state <- State.with_arg0 io.state value);
            positions=(fun values -> io.state <- State.with_pos io.state values);
            clear_functions=(fun () -> io.state <- State.with_funcs io.state []);clear_locals=(fun () -> io.state <- State.with_locals io.state []);
            condition=(fun value -> io.state <- State.with_cond io.state value);
            put_trap=(fun value -> io.state <- State.with_exit_trap io.state value);get_trap=(fun () -> io.state.State.state_exit_trap);
            flag=(fun which value -> io.state <- (match which with Shell_launch.Flag_errexit -> State.with_errexit io.state value
              | Shell_launch.Flag_nounset -> State.with_nounset io.state value | Shell_launch.Flag_xtrace -> State.with_xtrace io.state value | Shell_launch.Flag_pipefail -> State.with_pipefail io.state value));
            status=(fun value -> io.state <- State.with_status io.state value);
            environment=(fun () -> io.state.State.state_env);put_environment=(fun values -> io.state <- State.with_env io.state values);
            buffer=(fun () -> Buffer.create 256);read_descriptor=(read_fd io);index=String.index_opt;slice=String.sub;append=Buffer.add_string;contents=Buffer.contents;
            report=(fun (_,out) text -> out.e text);
          } in Shell_launch_adapter.run effects name args (stdin,out)
      | Command.Builtin_echo ->
          Shell_utilities_adapter.echo Shell_utilities_adapter.native_strings echo_escapes ~stdout:(fun text -> out.o text) args
      | Command.Builtin_printf ->
          Shell_utilities_adapter.printf printf_format ~assign:(set_var io)
            ~stdout:(fun text -> out.o text) ~stderr:(fun text -> out.e text) args
      | Command.Builtin_pwd -> out.o (io.state.State.state_cwd ^ "\n") >|= fun () -> 0
      | Command.Builtin_cd ->
          let effects : Vfs.node Shell_scope_adapter.cd_effects = {
            cd_canonical=scope_canonical;cd_environment=(fun()->io.state.State.state_env);
            cd_cwd=(fun()->io.state.State.state_cwd);resolve=(fun cwd path->Vfs.resolve ~cwd path);
            directory=(fun node->match node.Vfs.kind with Dir _->true|_->false);
            missing=(function Vfs.Err _->true|_->false);set_variable=(set_var io);
            put_cwd=(fun path->io.state<-State.with_cwd io.state path);
            cd_stdout=(fun text->out.o text);cd_stderr=(fun text->out.e text);
          }in let initial=Shell_scope_adapter.cd_prepare effects(Shell_scope.cd_start effects.cd_canonical args)in
          (match initial with
          |Shell_scope.Cd_report plan->
             (* Formatting still belongs to this command frame; terminal
                reporting must release it before invoking the writer. *)
             let canonical=effects.cd_canonical and stdout=effects.cd_stdout and stderr=effects.cd_stderr in
             let{Shell_scope.cd_stream;cd_text;cd_status}=Shell_scope.cd_report canonical plan in
             let write=match cd_stream with Shell_scope.Scope_stdout->stdout|Shell_scope.Scope_stderr->stderr in
             Shell_scope_adapter.output write cd_text cd_status
          |other->Fun.id(Shell_scope_adapter.cd_resume effects other))
      | Command.Builtin_tee ->
          Shell_path_io_adapter.tee path_io_native io out args stdin
      | Command.Builtin_ls ->
          Shell_ls_adapter.run {
            Shell_ls_adapter.native=Shell_ls_adapter.observations ~permissions:perm_bits ~time:Findx.ls_time;
            stdout=(fun text -> out.o text);stderr=(fun text -> out.e text);
            make_first=ref;get_first=(!);put_first=(:=);
          } ~resolve:(fun path -> fst(Vfs.resolve ~cwd:io.state.State.state_cwd path))
            ~is_vfs_error:(function Vfs.Err _ -> true | _ -> false) args
      | (Command.Builtin_mkdir | Command.Builtin_rm | Command.Builtin_touch) as mutation ->
          let effects = {
            Shell_mutation_adapter.lookup=(fun path -> Vfs.lookup ~cwd:io.state.State.state_cwd path);
            parent=(fun path -> Vfs.parent ~cwd:io.state.State.state_cwd path);
            absolute=abs io;mkdir_p=Vfs.mkdir_p;
            is_vfs_error=(function Vfs.Err _ -> true | _ -> false);
            entries=Vfs.entries;member=Hashtbl.mem;find=Hashtbl.find;
            kind=(fun (node:Vfs.node) -> match node.kind with Dir table -> Shell_mutation.Directory table | _ -> Shell_mutation.Other);
            length=Hashtbl.length;remove=Hashtbl.remove;
            create_table=Hashtbl.create;make_node=(fun table mode -> Vfs.mk (Dir table) mode);
            now=(fun () -> !Vfs.now ());mtime=(fun (node:Vfs.node) time -> node.mtime <- time);
            add=Vfs.add;write=(fun path data -> write_path io path data);report=(fun text -> out.e text);
          } in
          let operation = match mutation with Command.Builtin_mkdir -> Shell_mutation.Make_directory | Command.Builtin_rm -> Shell_mutation.Remove | _ -> Shell_mutation.Touch in
          Shell_mutation_adapter.run effects operation name args
      | Command.Builtin_cat -> Textutil.cat (ctx ()) args
      | Command.Builtin_head -> Textutil.head_tail ~tail:false (ctx ()) args
      | Command.Builtin_tail -> Textutil.head_tail ~tail:true (ctx ()) args
      | Command.Builtin_wc -> Textutil.wc (ctx ()) args
      | Command.Builtin_grep -> Search.grep (ctx ()) args
      | Command.Builtin_egrep ->
          let context,selected=Shell_compat_arguments_adapter.prefixed ctx "-E" args in
          Search.grep context selected
      | Command.Builtin_fgrep ->
          let context,selected=Shell_compat_arguments_adapter.prefixed ctx "-F" args in
          Search.grep context selected
      | Command.Builtin_rg -> Search.rg (ctx ()) args
      (* Claude Code's shell snapshot runs grep and find as its embedded
         ugrep and bfs, (exec -a ugrep /usr/bin/claude -G --ignore-files
         ...): the same searches, with their extra options dropped *)
      | Command.Builtin_ugrep ->
          let context,selected=Shell_compat_arguments_adapter.ugrep ctx ~ignore:"--ignore-files" ~hidden:"--hidden" ~encoding:"--encoding=" args in
          Search.grep context selected
      | Command.Builtin_bfs ->
          let context,selected=Shell_compat_arguments_adapter.bfs ctx ~sort:"-S" ~regex:"-regextype" ~default:"findutils-default" args in
          Findx.find context selected
      | Command.Builtin_sed -> Sed.run (ctx ()) args
      | Command.Builtin_find -> Findx.find (ctx ()) args
      | Command.Builtin_xargs -> Findx.xargs (ctx ()) args
      | Command.Builtin_sort -> Textutil.sort (ctx ()) args
      | Command.Builtin_uniq -> Textutil.uniq (ctx ()) args
      | Command.Builtin_cut -> Textutil.cut (ctx ()) args
      | Command.Builtin_tr -> Textutil.tr (ctx ()) args
      | Command.Builtin_seq -> Textutil.seq (ctx ()) args
      | Command.Builtin_tac -> Textutil.tac (ctx ()) args
      | Command.Builtin_rev -> Textutil.rev (ctx ()) args
      | Command.Builtin_paste -> Textutil.paste (ctx ()) args
      | Command.Builtin_comm -> Textutil.comm (ctx ()) args
      | Command.Builtin_diff -> Textutil.diff (ctx ()) args
      | Command.Builtin_cmp -> Textutil.cmp (ctx ()) args
      | Command.Builtin_mktemp -> Textutil.mktemp (ctx ()) args
      | Command.Builtin_md5sum ->
          let algorithm,context,selected=Shell_compat_arguments_adapter.checksum ctx name args in
          Textutil.checksum algorithm context selected
      | Command.Builtin_date -> Textutil.date (ctx ()) args
      | Command.Builtin_nl ->
          Shell_lines_adapter.nl {
            strings={Shell_lines.nonempty=(fun text -> text <> "");get=String.get};filter=List.filter;stdin;
            read_path=(fun path -> read_path io path);
          } {
            text=lines_text_effects;literals=lines_literals ();
            case=(fun reply ~ok ~error -> match reply with Ok text -> ok text | Error text -> error text);
            stdout=(fun text -> out.o text);stderr=(fun text -> out.e text);
          } args
      | Command.Builtin_cp ->
          let effects = {
            Shell_transfer_adapter.lookup=(fun path -> Vfs.lookup ~cwd:io.state.State.state_cwd path);
            kind=(fun (node:Vfs.node) -> match node.kind with Dir _ -> Shell_transfer.Node_directory | File _ -> Shell_transfer.Node_file | _ -> Shell_transfer.Node_other);
            resolve=(fun ~follow path -> Vfs.resolve ~follow ~cwd:io.state.State.state_cwd path);
            parent=(fun path -> Vfs.parent ~cwd:io.state.State.state_cwd path);is_vfs_error=(function Vfs.Err _ -> true | _ -> false);
            absolute=(abs io);basename=Filename.basename;join=Cmd.join;
            entries=Vfs.entries;find=Hashtbl.find_opt;remove=Hashtbl.remove;add=Vfs.add;
            copy=copy_node;now=(fun () -> !Vfs.now());mtime=(fun (node:Vfs.node) value -> node.mtime<-value);report=(fun text -> out.e text);
          } in Shell_transfer_adapter.run effects name args
      | Command.Builtin_type -> Shell_lookup_adapter.type_command {
            Shell_lookup_adapter.byte=(fun value->value.[0]);filter=List.filter;
            functions=(fun ()->io.state.State.state_funcs);has_function=List.mem_assoc;
            builtin=(fun value->List.mem value shell_builtins);lookup=path_lookup;output=out;
            stdout=(fun (output:out)text->output.o text);stderr=(fun (output:out)text->output.e text);
          } args
      | Command.Builtin_command_args -> command io args ~stdin out
      | Command.Builtin_command_path -> command io (List.tl args) ~stdin out
      | Command.Builtin_which -> Shell_lookup_adapter.which_command {
            Shell_lookup_adapter.byte=(fun value->value.[0]);filter=List.filter;
            functions=(fun ()->io.state.State.state_funcs);has_function=List.mem_assoc;
            builtin=(fun value->List.mem value shell_builtins);lookup=path_lookup;output=out;
            stdout=(fun (output:out)text->output.o text);stderr=(fun (output:out)text->output.e text);
          } name args
      | Command.Builtin_env ->
          let module P=Shell_scope in
          let effects=scope_environment_effects io out (fun args->command io args ~stdin out)in
          let initial=P.environment_prepare effects(P.environment_start args)in
          (match initial with P.Scope_environment_display _->Fun.id(P.run_environment effects initial)
          |other->P.run_environment effects other)
      | Command.Builtin_printenv ->
          let module P=Shell_scope in
          let effects=P.scoped_effects(scope_environment_effects io out (fun args->command io args ~stdin out))in
          let initial=P.printenv_start effects.P.Scoped.native args in
          (match initial with
          |P.Scope_print_fold _->P.run_scoped effects initial
          |other->Fun.id(P.run_scoped effects other))
      | (Command.Builtin_uname | Command.Builtin_whoami | Command.Builtin_hostname | Command.Builtin_nproc | Command.Builtin_id) as compatibility ->
          let operation = match compatibility with Command.Builtin_uname -> Shell_clock.Uname | Command.Builtin_whoami -> Shell_clock.Whoami | Command.Builtin_hostname -> Shell_clock.Hostname | Command.Builtin_nproc -> Shell_clock.Nproc | _ -> Shell_clock.Id in
          Shell_clock_adapter.compatibility (fun text -> out.o text) (clock_texts ()) operation args
      | Command.Builtin_sleep -> Shell_clock_adapter.sleep sleep_clock_effects 0. Int64.of_float Mirage_sleep.ns args
      | Command.Builtin_timeout ->
          Shell_clock_adapter.timeout_command {
            length=String.length;drop=Cmd.drop;all=String.for_all;
            delegate=(fun cmd -> command io cmd ~stdin out);
            missing=(fun () -> fail ~rc:125 (clock_texts ()).Shell_clock.timeout_missing);
          } args
      | Command.Builtin_time ->
          Shell_clock_adapter.time (fun () -> !Vfs.now ()) (fun cmd -> command io cmd ~stdin out) {
            now=(fun () -> !Vfs.now ());subtract=(fun now start -> now -. start);
            render=(fun dt -> Printf.sprintf "\nreal\t%dm%.3fs\nuser\t0m0.000s\nsys\t0m0.000s\n" (int_of_float (dt /. 60.)) (Float.rem dt 60.));
            emit=(fun text -> out.e text);
          } args
      | Command.Builtin_basename ->
          Shell_utilities_adapter.basename Shell_utilities_adapter.native_strings
            ~stdout:(fun text -> out.o text) ~stderr:(fun text -> out.e text) args
      | Command.Builtin_dirname ->
          Shell_utilities_adapter.dirname Shell_utilities_adapter.native_strings
            ~stdout:(fun text -> out.o text) ~stderr:(fun text -> out.e text) args
      | Command.Builtin_realpath ->
          let effects = {
            Shell_paths_adapter.core=path_core io;maximum=max_int;
            lookup=(fun path -> Vfs.lookup ~follow:false ~cwd:io.state.State.state_cwd path);
            view=(fun (node:Vfs.node) -> match node.kind with Symlink target -> Shell_paths.Path_symlink target | _ -> Shell_paths.Path_other);
            stdout=(fun text -> out.o text);stderr=(fun text -> out.e text);
          } in Shell_paths_adapter.run effects name args
      | Command.Builtin_chmod -> Shell_chmod_adapter.run {
          Shell_chmod_adapter.modes=mode_effects;
          options=(fun args->ignore(opt_flags args));
          resolve=(fun path->fst(Vfs.resolve ~cwd:io.state.State.state_cwd path));
          is_vfs_error=(function Vfs.Err _->true|_->false);
          dummy=(fun()->Vfs.mk(File{data=Vfs.Mem{b=Bytes.empty;size=0}})0);
          view=(fun (node:Vfs.node)->match node.kind with Dir table->Some table|_->None);
          iter=Hashtbl.iter;stderr=(fun text->out.e text);
        } args
      | Command.Builtin_apply_patch -> Shell_patch_adapter.command (patch_effects io out stdin) args
      | Command.Builtin_stat -> Shell_stat_adapter.run {
          Shell_stat_adapter.strings={Shell_stat.starts=starts_with;drop;get=String.get};
          resolve=(fun ~follow path->fst(Vfs.resolve ~follow ~cwd:io.state.State.state_cwd path));
          is_vfs_error=(function Vfs.Err _->true|_->false);
          kind=(fun n->match n.Vfs.kind with Dir _->Shell_stat.Directory|Symlink _->Shell_stat.Symlink|Chr _->Shell_stat.Character|_->Shell_stat.Other);
          size=Vfs.size;mode=(fun n->n.Vfs.mode);links=(fun n->n.Vfs.nlink);inode=(fun n->n.Vfs.ino);mtime=(fun n->n.Vfs.mtime);
          time=Textutil.strftime;float=(Printf.sprintf "%.0f");decimal=string_of_int;
          octal=(fun padded value->if padded then Printf.sprintf "%04o" value else Printf.sprintf "%o" value);
          permissions=perm_bits;buffer=Buffer.create;add=Buffer.add_string;char=Buffer.add_char;contents=Buffer.contents;length=String.length;
          stdout=(fun text->out.o text);stderr=(fun text->out.e text);
        } args
      | Command.Builtin_ln ->
          Shell_links_adapter.run {
            parse=opt_flags;length=List.length;lookup=(fun path -> Vfs.lookup ~cwd:io.state.State.state_cwd path);
            directory=(fun node -> match node.kind with Dir _ -> true | _ -> false);has;
            basename=Filename.basename;join=Cmd.join;parent=(fun path -> Vfs.parent ~cwd:io.state.State.state_cwd path);
            exists=(fun dir name -> Hashtbl.mem (Vfs.entries dir) name);
            symlink=(fun target mode -> Vfs.mk (Symlink target) mode);
            resolve=(fun path -> fst(Vfs.resolve ~cwd:io.state.State.state_cwd path));
            increment=(fun node -> node.nlink <- node.nlink + 1);add=Vfs.add;fail;
            recurse=(fun args -> command io ("ln" :: args @ [ "." ]) ~stdin out);
          } args
      | Command.Builtin_file ->
          Shell_file_adapter.run {
            strings=Shell_file_adapter.native_strings;filter=List.filter;
            resolve=(fun path -> fst(Vfs.resolve ~cwd:io.state.State.state_cwd path));
            view=(fun node -> match node.kind with Dir _ -> Shell_file.Directory | Builtin _ -> Shell_file.Builtin
              | Chr _ -> Shell_file.Character | _ -> Shell_file.Generic);
            read=Vfs.read_string;stdout=(fun text -> out.o text);
          } args
      | Command.Builtin_yes ->
          (* A pipe holds the command's whole output: retain the original 1000 lines. *)
          Fun.id (Shell_lines_adapter.yes lines_text_effects (fun text -> out.o text) (lines_literals ()) args)
      | Command.Builtin_external -> external_ io argv ~stdin out)

and external_ io argv ~stdin out =
  Shell_runtime_adapter.external_with runtime_external_native io out argv stdin

(* ---------- the interpreter ---------- *)

and run_script io (src : string) ~stdin out : int Lwt.t =
  match Shell_interpreter.script_prepare lex parse_tokens "sh: parser recursion budget exhausted\n" src with
  | Shell_interpreter.Script_report text -> out.e text >|= Shell_interpreter.script_reported
  | Shell_interpreter.Script_lex _|Shell_interpreter.Script_parse _ -> assert false
  | Shell_interpreter.Script_run script ->
  (* ---- running ---- *)
  let condition = {
    Shell_execution_adapter.get_condition=(fun () -> io.state.State.state_cond);
    put_condition=(fun value -> io.state <- State.with_cond io.state value);
  } in
  let in_cond f = Shell_execution_adapter.in_cond condition f in
  let rec run_list l ~stdin out =
    let effects : (cmd,Buffer.t) Shell_execution_adapter.effects = {
      condition;
      get_status=(fun () -> io.state.State.state_status);
      put_status=(fun value -> io.state <- State.with_status io.state value);
      get_errexit=(fun () -> io.state.State.state_errexit);
      get_pipefail=(fun () -> io.state.State.state_pipefail);
      is_negated=(function Syntax.Not _ -> true | _ -> false);
      run_command=(fun c -> run_cmd c ~stdin out);
      stage=(fun c input capture ->Shell_interpreter.stage {
        Shell_interpreter.Stage.stage_append=Buffer.add_string;override_output=(fun out writer->{out with o=writer});
        stage_scope=(subshell io);put_piped=(fun value->io.piped<-value);
        run_stage=(fun c stdin out->run_cmd c ~stdin out);
      }stdin out c input capture);
      capture=(fun () -> Buffer.create 256);contents=Buffer.contents;
      exit=(fun status -> Exit_shell status);
    } in Shell_execution_adapter.run_list effects l
  and run_cmd c ~stdin out =
    let module P = Shell_execution in
    let effects = {
      Shell_execution_adapter.command_condition=condition;
      pause=Lwt.pause;
      view=(function
        | Syntax.Simple items -> P.Command_simple_view items
        | Syntax.Not command -> P.Command_not_view command
        | Syntax.Group (body,rd) -> P.Command_group_view (body,rd)
        | Syntax.Subshell (body,rd) -> P.Command_subshell_view (body,rd)
        | Syntax.If (arms,otherwise,rd) -> P.Command_if_view (arms,otherwise,rd)
        | Syntax.While (until,condition,body,rd) -> P.Command_while_view (until,condition,body,rd)
        | Syntax.For (name,words,body,rd) -> P.Command_for_view (name,words,body,rd)
        | Syntax.Case (subject,arms,rd) -> P.Command_case_view (subject,arms,rd)
        | Syntax.Func (name,body) -> P.Command_function_view (name,body));
      simple=(fun items (stdin,out) -> exec_simple items ~stdin out);
      command=(fun command (stdin,out) -> run_cmd command ~stdin out);
      list=(fun body (stdin,out) -> run_list body ~stdin out);
      redirect=(fun rd (stdin,out) k -> with_redirs rd ~stdin out (fun ~stdin out -> k (stdin,out)));
      subshell=(fun body -> subshell io body);
      consumable=(Shell_interpreter.consumable {
        Shell_interpreter.Cache.make_cache=ref;read_cache=(!);write_cache=(:=);registry=(fun()-> !consumable);
        publish=(fun entries->consumable:=entries);same_source=(==);
      });
      expand_values=(fun words _ -> expand_all words);positions=(fun () -> io.state.State.state_pos);
      set_variable=(set_var io);
      classify_loop=(function Break depth -> P.Failure_break depth | Continue depth -> P.Failure_continue depth | error -> P.Failure_loop_other error);
      break=(fun depth -> Break depth);continue=(fun depth -> Continue depth);
      word=(function Syntax.W word -> Some word | _ -> None);
      expand_subject=(fun word _ -> expand ~glob:false ~split:false word);
      expand_pattern=(fun word _ -> expand ~pattern:true word);matches=Glob.matches;
      get_functions=(fun () -> io.state.State.state_funcs);
      put_functions=(fun functions -> io.state <- State.with_funcs io.state functions);
      classify=(function Unbound name -> P.Failure_unbound name | Cmd_failed status -> P.Failure_command status
        | Vfs.Err code -> P.Failure_filesystem code | error -> P.Failure_other error);
      simple_word=(function Syntax.Simple (Syntax.W word::_) -> Some word | _ -> None);
      strerror=Cmd.strerror;report=(fun text (_,out) -> out.e text);
      command_exit=(fun status -> Exit_shell status);
    } in Shell_execution_adapter.run_command effects (stdin,out) c
  (* expansion of one word: its text with the markers above kept *)
  and expand_marked ?(split = true) w =
    Shell_interpreter.marked {
      Shell_interpreter.Marked.marked_origin={Shell_interpreter.ifs_key="IFS";ifs_default=" \t\n"};
      marked_environment=(fun()->io.state.State.state_env);
      invoke_marked=(fun split ifs word->Shell_fields_adapter.marked ~split ~ifs word
      ~environment:(fun () -> io.state.State.state_cwd,io.state.State.state_env)
      ~variable:var_value
      ~command:(fun payload ->
        Shell_interpreter.capture {
          Shell_interpreter.Capture.allocate=Buffer.create;append=Buffer.add_string;contents=Buffer.contents;
          stderr=(fun()->out.e);output=(fun stdout stderr->{o=stdout;e=stderr});
          no_input=Cmd.no_input;script=(fun payload stdin output->run_script io payload ~stdin output);
          subshell=(subshell io);put_subst=(fun rc->io.state<-State.with_subst_status io.state rc);
          put_status=(fun rc->io.state<-State.with_status io.state rc);
        }payload)
      ~arithmetic:(fun payload ->
        Shell_interpreter.arithmetic {
          Shell_interpreter.Arithmetic.canonical={Shell_interpreter.arithmetic_space=" ";arithmetic_prefix="sh: ";arithmetic_separator=": ";arithmetic_newline="\n"};
          strings={native_encode=encode;native_join=String.concat;native_trim=String.trim;native_decimal=string_of_int};
          expand=(fun glob split word->expand ~glob ~split word);number=(arith_io io);
          numeric=(fun body->match body()with value->Shell_interpreter.Arithmetic_value value
            |exception Arith_error message->Shell_interpreter.Arithmetic_error message);
          report=(fun text->out.e text);failed=(fun status->Cmd_failed status);
        }payload))
    }split w
  and expand ?(glob = true) ?(split = true) ?(pattern = false) w =
    Shell_interpreter.expand_word {
      Shell_interpreter.Expansion.post_fields={Shell_interpreter.Fields.fields_origin={Shell_interpreter.ifs_key="IFS";ifs_default=" \t\n"};
        fields_environment=(fun()->io.state.State.state_env);fields_positions=(fun()->io.state.State.state_pos);
        prepare_fields=Shell_fields.expand_fields;
        resolve_fields=(fun plan->Shell_fields_adapter.fields(fun pattern->glob_paths io.state.State.state_cwd pattern)plan)};
      expand_marked=(fun split word->expand_marked ~split word);
    }glob split pattern w
  and expand_all ?glob ws = Shell_interpreter.all {
    Shell_interpreter.All.word=(function Syntax.W word->Some word|_->None);expand_all_word=(fun glob word->expand ?glob word);flatten=List.concat;
  }glob ws
  (* operands of ${...} operators: expanded words and patterns *)
  and word s = Shell_interpreter.operand {
    Shell_interpreter.Operand.op_origin={Shell_interpreter.operand_space=" ";operand_empty=""};op_encode=encode;
    op_expand=(fun glob split pattern word->expand ~glob ~split ~pattern word);op_join=String.concat;
  }Shell_interpreter.Operand_word s
  and pattern s = Shell_interpreter.operand {
    Shell_interpreter.Operand.op_origin={Shell_interpreter.operand_space=" ";operand_empty=""};op_encode=encode;
    op_expand=(fun glob split pattern word->expand ~glob ~split ~pattern word);op_join=String.concat;
  }Shell_interpreter.Operand_pattern s
  and var_value spec =
    let invoke=parameter_value ~get:(io_get io) ~set:(set_var io) ~word ~pattern ~arith:(arith_io io) ~report_error:out.e in
    Shell_interpreter.parameter {
      Shell_interpreter.Parameter_exec.parameter_positions=(fun()->io.state.State.state_pos);parameter_nounset=(fun()->io.state.State.state_nounset);
      invoke_parameter=(fun nounset positions spec->invoke ~nounset ~pos:positions spec);
    }spec
  and with_redirs ?(persist = false) ?line_delim items ~stdin out k =
    let module P = Shell_redirection in
    let scanner = {
      Shell_redirection_adapter.view=(function Syntax.W word -> P.Word word | Syntax.Redir operator -> P.Redirect operator | Syntax.Heredoc slot -> P.Heredoc slot | _ -> P.Other);
      expand=(fun word -> expand ~glob:false ~split:false word);
      buffer=(fun () -> Buffer.create 256);parse=int_of_string_opt;
    } in
    let effects = {
      Shell_redirection_adapter.scanner;
      channels=(fun () -> io.channels);put_channels=(fun value -> io.channels <- value);
      piped=(fun () -> io.piped);put_piped=(fun value -> io.piped <- value);
      channel=(channel io);set_channel=(set_channel io);closed=(fun () -> closed_channel);
      channel_output=(fun channel output -> {channel with output});
      stdout=(fun () -> out.o);stderr=(fun () -> out.e);null_writer=(fun () -> fun _ -> Lwt.return_unit);
      descriptor_writer=(fun fd -> write_fd io fd);buffer_writer=(fun buffer -> fun text -> Buffer.add_string buffer text;Lwt.return_unit);
      stdin;read_file=(read_path io);write_file=(fun append path text -> write_path ~append io path text);
      present=(fun path -> Vfs.lookup ~cwd:io.state.State.state_cwd path <> None);
      parent=(fun path -> ignore (Vfs.parent ~cwd:io.state.State.state_cwd path));is_vfs_error=(function Vfs.Err _ -> true | _ -> false);
      slot=(fun slot -> !slot);encode=encode_heredoc;read_descriptor=(read_fd io);
      append=Buffer.add_string;contents=Buffer.contents;contains=String.contains;read_channel=(fun input -> {input;output=closed_channel.output});
      report=out.e;body=(fun stdin stdout stderr -> k ~stdin {o=stdout;e=stderr});
    } in Shell_redirection_adapter.redirect effects ~persist ~delimiter:line_delim items
  (* a here-document body with an unquoted delimiter: $ ` and \ are special *)
  and encode_heredoc body = Shell_heredoc_adapter.encode scan_dollar body
  and exec_simple items ~stdin out =
    let effects = {
      Shell_simple_adapter.view=(function Syntax.W word -> Shell_simple.Token_word word | Syntax.Redir _ -> Shell_simple.Token_redirect | Syntax.Heredoc _ -> Shell_simple.Token_heredoc | _ -> Shell_simple.Token_other);
      reset=(fun () -> io.state <- State.with_subst_status io.state 0);
      expand=(fun word -> expand word);expand_assignment=(fun word -> expand ~glob:false ~split:false word);
      expand_test=(fun word -> Shell_interpreter.test {
        Shell_interpreter.Test.test_marked=(fun split word->expand_marked ~split word);
        test_text=(fun value->value.Shell_fields.marked_text);test_pattern=to_pattern;test_display=display;
      }word);
      environment=(fun () -> io.state.State.state_env);variable=(io_get io);set=(set_var io);unset=(unset_var io);
      xtrace=(fun () -> io.state.State.state_xtrace);trace_output=out.e;
      redirect=(fun ~persist ~delimiter items (stdin,out) body -> with_redirs ~persist ?line_delim:delimiter items ~stdin out (fun ~stdin out -> body (stdin,out)));
      substitution_status=(fun () -> io.state.State.state_subst_status);status=(fun () -> io.state.State.state_status);
      assign_builtin=(assign_builtin io);builtins;
      command=(fun argv (stdin,out) -> command io argv ~stdin out);exit=(fun status -> Exit_shell status);
      functions=(fun () -> io.state.State.state_funcs);positions=(fun () -> io.state.State.state_pos);
      put_positions=(fun values -> io.state <- State.with_pos io.state values);
      locals=(fun () -> io.state.State.state_locals);put_locals=(fun values -> io.state <- State.with_locals io.state values);
      run_function=(fun body (stdin,out) -> run_cmd body ~stdin out);return_status=(function Return status -> Some status | _ -> None);
      test=(test_eval io ~dbl:true);report=(fun (_,out) text -> out.e text);
    } in Shell_simple_adapter.run effects items (stdin,out)
  in
  run_list script ~stdin out

let run io argv=Shell_runtime_adapter.run_with runtime_top_native script_exit
 (fun io argv stdin out->command io argv ~stdin out)io "PWD" "PWD" argv
