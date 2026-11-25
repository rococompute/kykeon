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

include Shell_io.Layout
type spawn = Shell_io.spawn

let make_io = Shell_io.make_io

let channel_effects = Shell_channel_native.make
let channel_setter = Shell_channel_native.update_with List.remove_assoc
let channel, (read_fd, (write_fd, set_channel)) =
  Shell_channel_native.bind_endpoints channel_effects channel_setter
let closed_channel = Shell_channel_native.closed Lwt.return Lwt.return_unit ""

let starts_with = Cmd.starts_with
let drop = Cmd.drop

let is_name = Words.is_name
let assign_parts = Shell_public_providers.assign_parts Words.assign_parts
let is_assign = Words.is_assign

(* the shell's own parameters, then variables *)
let natural_index value =
  Shell_api.checked_index (fun () -> invalid_arg "negative shell index") value
let api_value_native = Shell_public_providers.value_api
  State.value_kind_with State.found_value_with State.value_message_with
  (fun () -> assert false) (fun () -> assert false)
let io_get = Shell_public_providers.state_reader
  (State.value_get int_of_string_opt string_of_int Fun.id natural_index)
  (Shell_api.state_value api_value_native failwith invalid_arg) Fun.id

let set_var = Shell_public_providers.update_two State.set_var
let unset_var = Shell_public_providers.update_one State.unset_var
let make_local = Shell_public_providers.update_one State.make_local
let assign_builtin = Shell_public_providers.update_two State.assign_builtin

(* ---------- arithmetic: $(( )), (( )), let ---------- *)

let arith_tokens expr =
  Shell_public_providers.arithmetic_tokens Shell_arith.tokenize
    Shell_arith.token_view Shell_arith.token_result_with int_of_string_opt
    (fun n -> `N n) (fun name -> `V name) (fun op -> `O op)
    "arithmetic token budget exhausted" expr

let arithmetic_evaluator = Shell_arith.evaluator_with int_of_string_opt string_of_int
let arith ~get ~set expr =
  Shell_public_providers.arithmetic arithmetic_evaluator ~get ~set expr

let arith_io io expr = Shell_public_providers.arithmetic_io arith io_get set_var io expr

let parameter_value ~nounset ~pos ~get ~set ~word ~pattern ~arith ~report_error spec =
  Shell_public_providers.parameter_value Shell_expand_runtime.parameter_value
    nounset pos get set word pattern arith report_error spec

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

let scanner_api_native = Shell_scanner_provider.scanner String.length

(* index just past the ')' that closes the '(' at i, skipping quotes *)
let close_paren src i = Shell_scanner_api.close_paren scanner_api_native src i
let close_brace src i = Shell_scanner_api.close_brace scanner_api_native src i

(* $'...': ANSI-C quoting *)
let ansi_c = Words.ansi_c

(* a $... expansion at src.[i]: [mark] adds a marker (or [add] the plain
   text); returns the index after it *)
let scan_dollar src i ~quoted ~mark ~add =
  (* Preserve the original non-tail frame in bytecode. Native optimization
     still releases consumed input and the unused callback before emission. *)
  Fun.id (Shell_scanner_api.scan_dollar scanner_api_native src i quoted mark add)

(* a tilde-prefix at src.[i] = '~': the login name after it (often "")
   and where it ends, when it ends at a '/', the end of the word, or (in an
   assignment's value) a ':' *)
let tilde_prefix src i ~assignment =
  Shell_scanner_api.tilde_prefix scanner_api_native src i assignment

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
  Shell_public_providers.glob_paths Shell_fields_native.paths
    (fun cwd path -> Vfs.lookup ~cwd path) Cmd.sorted_entries cwd "." pattern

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

let lines = Cmd.lines
let unlines = Cmd.unlines

let abs = Shell_path_provider.absolute State.read_directory (fun cwd path -> Vfs.normalize ~cwd path)

let path_io_native =
  (* Keep the result constructors and their payloads at the original literal sites. *)
  Shell_path_provider.make_with_owner (Ok "") (Ok "") (Error "Is a directory")
    State.read_directory (fun cwd path -> Vfs.resolve ~cwd path)
    Cmd.builtin_image Cmd.strerror Vfs.read_string Vfs.size Vfs.truncate Vfs.write_bytes
    (fun cwd path -> Vfs.parent ~cwd path) (fun data -> Vfs.new_file data) Vfs.add
let read_path, write_path = Shell_path_provider.bind_endpoints path_io_native

let opt_flags = Shell_output.opt_flags
let has fl c = List.mem c fl
let echo_escapes = Shell_output_native.echo_escapes

(* quoting as bash's printf %q and set -x write it *)
let shell_quote = Words.shell_quote
let backslash_quote = Words.backslash_quote


(* Canonical data stays in this compilation unit: environment keys and the
   public builtin-name strings keep the aliases existing callers can observe. *)
let scope_canonical : Shell_scope.canonical =
  Shell_scope_provider.canonical_fields "local" "sh: local: can only be used in a function\n"
    "PATH" "HOME" "OLDPWD" "OLDPWD" "PWD" "/usr/bin:/bin" "/" "."
    ": filename argument required\n" "\n" "\000" "-0"

let scope_native : Shell_scope.intrinsics =
  Shell_scope_provider.intrinsic_fields Sys.opaque_identity String.get String.contains
    String.split_on_char is_assign assign_parts shell_quote unlines (List.sort compare)

let scope_environment_effects io out run_command =
  Shell_scope_provider.environment_for State.assign_builtin State.set_arguments State.with_env
    scope_native scope_canonical io out run_command

let scope_path_factory =
  Shell_scope_provider.path_effects (fun cwd path -> Vfs.lookup ~cwd path) scope_native scope_canonical
let scope_path_effects io =
  scope_path_factory (fun () -> io.state.State.state_env) (fun () -> io.state.State.state_cwd)

let scope_source_effects io out run_source =
  Shell_scope_provider.source_for State.with_pos (scope_path_effects io) io (read_path io)
    run_source out

(* printf FORMAT ARGS: the format is reused while arguments remain *)
let printf_format = Shell_output_native.printf_format

(* test / [ / [[ : args are (text, pattern) pairs *)
let test_eval_with
    ~(native_map : (Vfs.node, Regex.t, Re.Group.t) Shell_predicates.test_intrinsics ->
      (Vfs.node, Regex.t, Re.Group.t) Shell_predicates.test_intrinsics)
    ~(effects_map : (Vfs.node, Regex.t, Re.Group.t) Shell_predicates.test_effects ->
      (Vfs.node, Regex.t, Re.Group.t) Shell_predicates.test_effects)
    io ~dbl (args : (string * string) list) : (bool, string) result =
  Shell_checked_commands.evaluate io native_map effects_map (io_get io) (set_var io) (arith_io io) dbl args

let test_eval = test_eval_with ~native_map:Fun.id ~effects_map:Fun.id

(* expr ARGS: GNU expr's grammar *)
let expr_eval = Shell_predicates.expr_eval_with Shell_predicates_native.expr_native

(* ---------- apply_patch (Codex patch format) ---------- *)

let patch_effects io out stdin =
  Shell_patch_provider.make abs (fun cwd path -> Vfs.parent ~cwd path)
    read_path (fun owner path text -> write_path owner path text) io out stdin

let apply_patch io text out = Shell_patch.apply (patch_effects io out Cmd.no_input) text

(* ---------- file commands that stay here ---------- *)

let perm_bits (n : Vfs.node) = Shell_permissions.perm_bits n.mode

(* Public mode application retains the original synchronous API. *)
let mode_effects =
  Shell_vfs_commands.modes int_of_string_opt String.split_on_char String.length String.get drop String.fold_left
let apply_mode spec node = Shell_chmod.apply_mode mode_effects spec node

let copy_effects = Shell_vfs_commands.clone_effects
let copy_node node = Shell_vfs_commands.copy copy_effects node

(* Canonical path keeps the public missing-component threshold. *)
let path_core io = Shell_vfs_commands.path_core io "/"
let canonical io ~missing path = Shell_paths.canonical (path_core io) missing path
let relative_to ~base path = Shell_paths.relative Shell_paths.native_strings base path

(* ---------- commands ---------- *)

(* stdin sources that `read` consumes a line at a time (a while loop's
   input), keyed by the closure itself *)
let consumable : ((unit -> string Lwt.t) * string option ref) list ref = ref []

(* Keep the returned literal in Shell's native constant pool, shared with
   closed_channel just as the original prompt-input branch. *)
let runtime_input_empty = Shell_external_provider.empty_input Lwt.map ""
let runtime_external_native =
  Shell_external_provider.make_with_owner (Shell_runtime.prompt_input Mirage_sleep.ns runtime_input_empty)
    State.read_environment State.read_directory

let runtime_exit_view = Shell_external_provider.exit_view
let runtime_scope_native = Shell_runtime_scope.scope_operations
let script_exit, subshell = Shell_external_provider.bind_scope
  Shell_runtime.script_exit Shell_runtime.subshell_with runtime_exit_view runtime_scope_native
let runtime_top_native = Shell_runtime_top.make_top read_fd write_fd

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
  Shell_lexical_native.lex ~empty_reference:(fun () -> ref "") src

let parse_tokens toks =
  (* Bytecode retains the caller while the successful option is materialized. *)
  Fun.id (Shell_api.parsed (Syntax.parse toks))

let command_name_native =
  Shell_command_envelope_provider.names String.contains Filename.basename (fun cwd name -> Vfs.lookup ~cwd name)
let command_context_native = Shell_command_envelope_provider.make_context_defaults

(* Native scalar and literal representations for the checked command policy. *)
let clock_texts =
  Shell_text_provider.clocks "Linux" "mirage" "6.8.0-mirage" "#1 SMP" "aarch64" "GNU/Linux"
    "agent" "1000" "uid=1000(agent) gid=1000(agent) groups=1000(agent)"
    "agent\n" "mirage\n" "1\n" "timeout: missing operand\n" "\n"
let unset_builtin, (trap_builtin, shift_builtin) = Shell_state_builtins.fixed_updates
let sleep_clock_effects =
  Shell_text_provider.sleep List.fold_left String.length String.get String.sub float_of_string
    (fun () -> 0.) 1. 60. 3600. 86400. 1e9 ( *. ) ( +. )

(* Original literal sites and scalar/string/list operations for nl/yes. *)
let lines_literals = Shell_text_provider.lines "y" " " "\n" "" "" "nl: " "\n"
let lines_text_effects =
  Shell_text_provider.make_lines String.concat ( ^ ) Cmd.lines List.mapi List.init
    (fun index text -> Printf.sprintf "%6d\t%s\n" index text)

let fixed_tools =
  Shell_command_tools.tools
    (fun context args -> Textutil.head_tail ~tail:false context args)
    (fun context args -> Textutil.head_tail ~tail:true context args)

let lookup_effects io out lookup =
  Shell_lookup_provider.make io out (fun name -> List.mem name shell_builtins) lookup

let external_ io argv ~stdin out =
  Shell_runtime.external_with runtime_external_native io out argv stdin

let source_command, (export_command, (set_command, (environment_command, (printenv_command, directory_command)))) =
  Shell_command_scope.routes scope_environment_effects scope_source_effects
    State.with_cwd Vfs.resolve scope_canonical set_var

(* BEGIN SOMA GENERATED SHELL COMMAND DISPATCH *)
let command_body =
  let module Checked : sig
    (* Generated from soma/shell_command_dispatch.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >

    val fst : ('a1 * 'a2) -> 'a1


    val __soma_brand_list : < >


    val __soma_brand_buffer : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_result : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >


    val __soma_brand_builtin_kind : < >

    type 's command = 's Shell_parser.command

    type 'c shell_state = 'c Shell_state.shell_state

    type io =
      Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io

    type out =
      Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out


    val __soma_brand_entry0 : < >

    type builtin =
      Soma_enum_b2156c4ecd20a12af45404fb3ee7e1403d3e5fdfdf0611a2dac9dcc98a3ce995.t

    type context = Cmd.ctx

    type node = Vfs.node

    type kind = Vfs.kind

    type scalar = float

    type time_word = Int64.t

    type envelope =
      Soma_enum_31209790beca19b83802774e81eb9dae4e3e57486581716179f15c9c87dfae0e.t

    type ('i, 'n) names = ('i, 'n) Shell_command_envelope.name_effects

    type ('i, 'o, 'w, 'u, 'r, 'c, 'd) contexts =
      ('i, 'o, 'w, 'u, 'r, 'c, 'd) Shell_command_envelope.contexts

    type nested = Shell_command_envelope_native.nested_run

    type 'n paths = 'n Shell_scope.path_effects

    type utility_strings = Shell_utilities.strings

    type line_effects = Shell_lines.text_effects

    type line_literals = Shell_lines.literals

    type ('i, 'n, 'b, 'o, 'u) path_io_type =
      ('i, 'n, 'b, 'o, 'u) Shell_path_io.effects

    type ('n, 'h, 'm) mutation_effects_type = ('n, 'h, 'm) Shell_mutation.effects

    type mutation = Shell_mutation.operation

    type ('n, 'f, 'c) listing = ('n, 'f, 'c) Shell_ls.runtime

    type compatibility = Shell_clock.compatibility

    type texts = Shell_clock.text_pool

    type 'f sleep_effects_type = 'f Shell_clock.sleep_effects

    type timeout_effects = Shell_clock.timeout_effects

    type 'f time_effects = 'f Shell_clock.time_finish

    type 'c compat_strings = 'c Shell_compat_arguments.arguments_intrinsics

    type 'n modes = 'n Shell_chmod.mode_effects

    type core_paths = Shell_vfs_commands.core_paths

    type ('n, 'q) patch_effects_type = ('n, 'q) Shell_patch.effects

    type ('n, 'b, 't) stat_effects = ('n, 'b, 't) Shell_stat.effects

    type 'n file_effects = 'n Shell_file.operations

    val stdout :
      (unit, out -> string -> unit Soma_handles.promise) Soma_effect.callback

    val stderr :
      (unit, out -> string -> unit Soma_handles.promise) Soma_effect.callback

    val io_state :
      (unit, io -> string Soma_handles.reference command shell_state)
      Soma_effect.callback

    val directory :
      (unit, string Soma_handles.reference command shell_state -> string)
      Soma_effect.callback

    val pure : (unit, 'a1 -> 'a1 Soma_handles.promise) Soma_effect.callback

    val map :
      (unit, ('a1 -> 'a2) -> 'a1 Soma_handles.promise -> 'a2
      Soma_handles.promise) Soma_effect.callback

    val different : (unit, 'a1 -> 'a1 -> bool) Soma_effect.callback

    val borrow :
      (unit, ('a1, 'a2) Soma_effect.callback -> 'a1 -> 'a2) Soma_effect.callback

    val length : (unit, string -> Uint63.t) Soma_effect.callback

    val byte : (unit, string -> Uint63.t -> char) Soma_effect.callback

    val concat : (unit, string -> string list -> string) Soma_effect.callback

    val append : (unit, string -> string -> string) Soma_effect.callback

    val tail : (unit, string list -> string list) Soma_effect.callback

    val filter :
      (unit, (string -> bool) -> string list -> string list) Soma_effect.callback

    val all : (unit, (char -> bool) -> string -> bool) Soma_effect.callback

    val drop : (unit, Uint63.t -> string -> string) Soma_effect.callback

    val buffer0 : (unit, Uint63.t -> Soma_effect.text_buffer) Soma_effect.callback

    val iter : (unit, (char -> unit) -> string -> unit) Soma_effect.callback

    val add_char :
      (unit, Soma_effect.text_buffer -> char -> unit) Soma_effect.callback

    val add_text :
      (unit, Soma_effect.text_buffer -> string -> unit) Soma_effect.callback

    val contents : (unit, Soma_effect.text_buffer -> string) Soma_effect.callback

    val index : (unit, string -> char -> Uint63.t option) Soma_effect.callback

    val substring :
      (unit, string -> Uint63.t -> Uint63.t -> string) Soma_effect.callback

    val string_table :
      (Uint63.t, (string, node) Soma_effect.table) Soma_effect.callback

    val make_node : (unit, kind -> Uint63.t -> node) Soma_effect.callback

    val directory_kind :
      ((string, node) Soma_effect.table, kind) Soma_effect.callback

    val vfs_fault : (Soma_handles.exception_value, bool) Soma_effect.callback

    val assertion :
      (string * (Uint63.t * Uint63.t), Soma_handles.exception_value)
      Soma_effect.callback

    val make_directory : (unit, mutation) Soma_effect.callback

    val remove : (unit, mutation) Soma_effect.callback

    val touch : (unit, mutation) Soma_effect.callback

    val uname : (unit, compatibility) Soma_effect.callback

    val whoami : (unit, compatibility) Soma_effect.callback

    val hostname : (unit, compatibility) Soma_effect.callback

    val nproc : (unit, compatibility) Soma_effect.callback

    val identity : (unit, compatibility) Soma_effect.callback

    val zero_float : (unit, scalar) Soma_effect.callback

    val minute_divide : (unit, scalar) Soma_effect.callback

    val minute_remainder : (unit, scalar) Soma_effect.callback

    val integer : (unit, scalar -> Uint63.t) Soma_effect.callback

    val subtract : (unit, scalar -> scalar -> scalar) Soma_effect.callback

    val divide : (unit, scalar -> scalar -> scalar) Soma_effect.callback

    val remainder : (unit, scalar -> scalar -> scalar) Soma_effect.callback

    val render_time : (unit, Uint63.t -> scalar -> string) Soma_effect.callback

    val wide : (unit, scalar -> time_word) Soma_effect.callback

    val sleep_ns :
      (unit, time_word -> unit Soma_handles.promise) Soma_effect.callback

    val clock :
      (unit, (unit -> scalar) Soma_handles.reference) Soma_effect.callback

    val read_clock :
      (unit, (unit -> scalar) Soma_handles.reference -> unit -> scalar)
      Soma_effect.callback

    val maximum : (unit, Uint63.t) Soma_effect.callback

    val timeout_record :
      (unit, (string -> Uint63.t) -> (Uint63.t -> string -> string) -> ((char ->
      bool) -> string -> bool) -> (string list -> Uint63.t Soma_handles.promise)
      -> (unit -> Uint63.t Soma_handles.promise) -> timeout_effects)
      Soma_effect.callback

    val time_record :
      (unit, (unit -> scalar) -> (scalar -> scalar -> scalar) -> (scalar ->
      string) -> (string -> unit Soma_handles.promise) -> scalar time_effects)
      Soma_effect.callback

    val timeout_missing : (texts, string) Soma_effect.callback

    type resolve_call =
      Soma_callable_fac4d25cc14ba9f3d4ae467cb1a9b376d760bd65c062e15cf28f91e5ba3a45f2.t

    val resolve_native : (unit, resolve_call) Soma_effect.callback

    val resolve :
      (unit, resolve_call -> bool option -> Uint63.t option -> string -> string
      -> node * string) Soma_effect.callback

    type lookup_call =
      Soma_callable_0235ceecb0a5ef22ae54e55cf1684dd51fffefcd213f675ee366eadd563fd9c8.t

    val lookup_native : (unit, lookup_call) Soma_effect.callback

    val lookup :
      (unit, lookup_call -> bool option -> string -> string -> node option)
      Soma_effect.callback

    type parent_call =
      Soma_callable_2721edfa759ee05f561fd53a0cd7d3d9cfb19a89a5ac4a757508b93401331f31.t

    val parent_native : (unit, parent_call) Soma_effect.callback

    val parent :
      (unit, parent_call -> string -> string -> node * string)
      Soma_effect.callback

    type predicate_call =
      Soma_callable_166430040692762d10066f9bd5e8c30dda1228f5fb3c4aa52823191b8a8ab487.t

    val predicate_native : (unit, predicate_call) Soma_effect.callback

    val predicate :
      (unit, predicate_call -> io -> bool -> (string * string) list -> (bool,
      string) Stdlib.result) Soma_effect.callback

    type external_call =
      Soma_callable_5d4074fd380539f367d3b9be6cfcb04c6b1c34ca766c5d98f7d2d2a0fe02b9aa.t

    val external_native : (unit, external_call) Soma_effect.callback

    val external0 :
      (unit, external_call -> io -> string list -> (unit -> string
      Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val names_value : (unit, (io, node) names) Soma_effect.callback

    val contexts_value :
      (unit, (io, out, string -> unit Soma_handles.promise, unit -> string
      Soma_handles.promise, nested, context, io * out) contexts)
      Soma_effect.callback

    val enter :
      (unit, (io, node) names -> io -> string list -> envelope)
      Soma_effect.callback

    val context_for :
      (unit, (io, out, string -> unit Soma_handles.promise, unit -> string
      Soma_handles.promise, nested, context, io * out) contexts -> (io -> string
      list -> (unit -> string Soma_handles.promise) -> out -> Uint63.t
      Soma_handles.promise) -> io -> (unit -> string Soma_handles.promise) -> out
      -> context) Soma_effect.callback

    val path_effects : (unit, io -> node paths) Soma_effect.callback

    val path_lookup :
      (unit, node paths -> string -> string option) Soma_effect.callback

    val classify :
      (unit, (unit -> bool) -> string -> string list -> builtin)
      Soma_effect.callback

    val jj : (unit, string list -> string) Soma_effect.callback

    val inbox :
      (unit, context -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val source_command :
      (unit, (io -> string -> (unit -> string Soma_handles.promise) -> out ->
      Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
      Soma_handles.promise) -> out -> string -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val export_command :
      (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
      -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
      Soma_handles.promise) -> out -> string -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val set_command :
      (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
      -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
      Soma_handles.promise) -> out -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val environment_command :
      (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
      -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
      Soma_handles.promise) -> out -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val printenv_command :
      (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
      -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
      Soma_handles.promise) -> out -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val directory_command :
      (unit, io -> string list -> (unit -> string Soma_handles.promise) -> out ->
      string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val unset :
      (unit, io -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val shift :
      (unit, io -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val trap :
      (unit, io -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val exit :
      (unit, io -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val flow_return :
      (unit, io -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val flow_break :
      (unit, string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val flow_continue :
      (unit, string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val consumable :
      (unit, ((unit -> string Soma_handles.promise) * string option
      Soma_handles.reference) list Soma_handles.reference) Soma_effect.callback

    val set_variable : (unit, io -> string -> string -> unit) Soma_effect.callback

    val read :
      (unit, io -> ((unit -> string Soma_handles.promise) * string option
      Soma_handles.reference) list Soma_handles.reference -> (unit -> string
      Soma_handles.promise) -> (Uint63.t -> Soma_effect.text_buffer) -> ((char ->
      unit) -> string -> unit) -> (Soma_effect.text_buffer -> char -> unit) ->
      (Soma_effect.text_buffer -> string) -> (string -> string -> unit) -> string
      list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val expr :
      (unit, string list -> (string, string) Stdlib.result) Soma_effect.callback

    val arithmetic : (unit, io -> string -> Uint63.t) Soma_effect.callback

    val checked :
      (unit, out -> (bool -> (string * string) list -> (bool, string)
      Stdlib.result) -> (string list -> (string, string) Stdlib.result) ->
      (string -> string list -> string) -> (string -> Uint63.t) -> builtin ->
      string -> string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val builtins : (unit, string list) Soma_effect.callback

    val shell_builtins : (unit, string list) Soma_effect.callback

    val starts : (unit, string -> string -> bool) Soma_effect.callback

    val unlines : (unit, string list -> string) Soma_effect.callback

    val complete :
      (unit, io -> out -> string list -> string list -> (string -> string ->
      bool) -> (string list -> string) -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val wrapper : (unit, string) Soma_effect.callback

    val no_input :
      (unit, unit -> string Soma_handles.promise) Soma_effect.callback

    val read_path :
      (unit, io -> string -> (string, string) Stdlib.result Soma_handles.promise)
      Soma_effect.callback

    type write_call =
      Soma_callable_09d1621487fd79db17fd539c6a7dcffbac749df4be83010f3678ce22e38b72c3.t

    val write_native : (unit, write_call) Soma_effect.callback

    val write_path :
      (unit, write_call -> bool option -> io -> string -> string -> unit
      Soma_handles.promise) Soma_effect.callback

    val read_fd :
      (unit, io -> Uint63.t -> Uint63.t -> string Soma_handles.promise)
      Soma_effect.callback

    val subshell :
      (unit, io -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val script_exit :
      (unit, (unit, Uint63.t Soma_handles.promise) Soma_effect.callback ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val launch :
      (unit, io -> string -> (unit -> string Soma_handles.promise) -> (string ->
      (string, string) Stdlib.result Soma_handles.promise) -> (Uint63.t ->
      Uint63.t -> string Soma_handles.promise) -> ((unit, Uint63.t
      Soma_handles.promise) Soma_effect.callback -> Uint63.t
      Soma_handles.promise) -> ((unit, Uint63.t Soma_handles.promise)
      Soma_effect.callback -> Uint63.t Soma_handles.promise) -> (string -> ((unit
      -> string Soma_handles.promise) * out) -> Uint63.t Soma_handles.promise) ->
      (Uint63.t -> Soma_effect.text_buffer) -> (string -> char -> Uint63.t
      option) -> (string -> Uint63.t -> Uint63.t -> string) ->
      (Soma_effect.text_buffer -> string -> unit) -> (Soma_effect.text_buffer ->
      string) -> string -> string list -> (unit -> string Soma_handles.promise)
      -> out -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val strings : (unit, utility_strings) Soma_effect.callback

    val escape : (unit, string -> string * bool) Soma_effect.callback

    val echo :
      (unit, utility_strings -> (string -> string * bool) -> (string -> unit
      Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val echo_to :
      (unit, (utility_strings -> (string -> string * bool) -> (string -> unit
      Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) ->
      utility_strings -> (string -> string * bool) -> out -> string list ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val printf_format :
      (unit, string -> string list -> string * string list) Soma_effect.callback

    val printf :
      (unit, (string -> string list -> string * string list) -> (string -> string
      -> unit) -> (string -> unit Soma_handles.promise) -> (string -> unit
      Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val printf_to :
      (unit, ((string -> string list -> string * string list) -> (string ->
      string -> unit) -> (string -> unit Soma_handles.promise) -> (string -> unit
      Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) ->
      (string -> string list -> string * string list) -> (string -> string ->
      unit) -> out -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val read_directory :
      (unit, string Soma_handles.reference command shell_state -> string)
      Soma_effect.callback

    val pwd :
      (unit, (string Soma_handles.reference command shell_state -> string) ->
      (string -> string -> string) -> string -> io -> out -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val path_io :
      (unit, (io, node, Bytes.t, out, unit -> string Soma_handles.promise)
      path_io_type) Soma_effect.callback

    val tee :
      (unit, (io, node, Bytes.t, out, unit -> string Soma_handles.promise)
      path_io_type -> io -> out -> string list -> (unit -> string
      Soma_handles.promise) -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val permissions : (unit, node -> string) Soma_effect.callback

    val ls_time : (unit, scalar -> string) Soma_effect.callback

    val directory_listing :
      (unit, (node -> string) -> (scalar -> string) -> out -> (node, scalar, bool
      Soma_handles.reference) listing) Soma_effect.callback

    val ls :
      (unit, (node, scalar, bool Soma_handles.reference) listing -> (string ->
      node) -> (Soma_handles.exception_value -> bool) -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val absolute : (unit, io -> string -> string) Soma_effect.callback

    val mutation_effects :
      (unit, (string -> string -> node option) -> (string -> string ->
      node * string) -> (string -> string) -> (Soma_handles.exception_value ->
      bool) -> (Uint63.t -> (string, node) Soma_effect.table) -> ((string, node)
      Soma_effect.table -> Uint63.t -> node) -> (string -> string -> unit
      Soma_handles.promise) -> io -> out -> (node, (string, node)
      Soma_effect.table, scalar) mutation_effects_type) Soma_effect.callback

    val mutate :
      (unit, (node, (string, node) Soma_effect.table, scalar)
      mutation_effects_type -> mutation -> string -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val tools :
      (unit, (unit -> Uint63.t Soma_handles.promise) -> builtin -> (unit ->
      context) -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val compat : (unit, context compat_strings) Soma_effect.callback

    val grep :
      (unit, context -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val find :
      (unit, context -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val checksum :
      (unit, string -> context -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val prefixed :
      (unit, string list -> context compat_strings -> (unit -> context) -> string
      -> (context -> string list -> Uint63.t Soma_handles.promise) -> string list
      -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val ugrep :
      (unit, string list -> context compat_strings -> (unit -> context) -> string
      -> string -> string -> (context -> string list -> Uint63.t
      Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val bfs :
      (unit, string list -> context compat_strings -> (unit -> context) -> string
      -> string -> string -> (context -> string list -> Uint63.t
      Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val checksum_route :
      (unit, string list -> context compat_strings -> (unit -> context) -> string
      -> (string -> context -> string list -> Uint63.t Soma_handles.promise) ->
      string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val lines : (unit, line_effects) Soma_effect.callback

    val line_texts : (unit, unit -> line_literals) Soma_effect.callback

    type line_input = Shell_lines.input_effects

    type line_output = Shell_lines.output_effects

    val nl :
      (unit, line_input -> line_output -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val nl_route :
      (unit, (line_input -> line_output -> string list -> Uint63.t
      Soma_handles.promise) -> (string -> bool) -> (string -> Uint63.t -> char)
      -> ((string -> bool) -> string list -> string list) -> (unit -> string
      Soma_handles.promise) -> (string -> (string, string) Stdlib.result
      Soma_handles.promise) -> line_effects -> line_literals -> (string -> unit
      Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string
      list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val copy_node : (unit, node -> node) Soma_effect.callback

    val copy :
      (unit, io -> out -> (string -> string) -> (node -> node) -> string ->
      string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    type ('f, 'o) lookup_effects_type = ('f, 'o) Shell_lookup.effects

    val lookup_effects :
      (unit, io -> out -> (string -> string option) -> ((string * string
      Soma_handles.reference command) list, out) lookup_effects_type)
      Soma_effect.callback

    val type_command :
      (unit, ((string * string Soma_handles.reference command) list, out)
      lookup_effects_type -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val which :
      (unit, ((string * string Soma_handles.reference command) list, out)
      lookup_effects_type -> string -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val clock_texts : (unit, unit -> texts) Soma_effect.callback

    val compatibility_output :
      (unit, (string -> unit Soma_handles.promise) -> texts -> compatibility ->
      string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val sleep_effects : (unit, scalar sleep_effects_type) Soma_effect.callback

    val sleep :
      (unit, scalar sleep_effects_type -> scalar -> (scalar -> time_word) ->
      (time_word -> unit Soma_handles.promise) -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val timeout :
      (unit, timeout_effects -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val time :
      (unit, (unit -> scalar) -> (string list -> Uint63.t Soma_handles.promise)
      -> scalar time_effects -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val strip : (unit, utility_strings -> string -> string) Soma_effect.callback

    val basename :
      (unit, (utility_strings -> string -> string) -> utility_strings -> (string
      -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) ->
      string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val dirname :
      (unit, (utility_strings -> string -> string) -> utility_strings -> (string
      -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) ->
      string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val path_to :
      (unit, ((utility_strings -> string -> string) -> utility_strings -> (string
      -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) ->
      string list -> Uint63.t Soma_handles.promise) -> (utility_strings -> string
      -> string) -> utility_strings -> out -> string list -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val path_core : (unit, io -> core_paths) Soma_effect.callback

    val realpath :
      (unit, io -> out -> core_paths -> Uint63.t -> string -> string list ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val mode_effects : (unit, node modes) Soma_effect.callback

    val opt_flags :
      (unit, string list -> char list * string list) Soma_effect.callback

    val chmod :
      (unit, io -> out -> node modes -> (string list -> char list * string list)
      -> string list -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val patch_effects :
      (unit, io -> out -> (unit -> string Soma_handles.promise) -> (node, string
      Soma_effect.vector) patch_effects_type) Soma_effect.callback

    val patch :
      (unit, (node, string Soma_effect.vector) patch_effects_type -> string list
      -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val strftime : (unit, string -> scalar -> string) Soma_effect.callback

    val stat_inspection :
      (unit, (bool -> string -> string -> node) -> (string -> scalar -> string)
      -> (node -> string) -> io -> out -> (node, Soma_effect.text_buffer, scalar)
      stat_effects) Soma_effect.callback

    val stat :
      (unit, (node, Soma_effect.text_buffer, scalar) stat_effects -> string list
      -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val has : (unit, char list -> char -> bool) Soma_effect.callback

    val link :
      (unit, io -> (string list -> char list * string list) -> (char list -> char
      -> bool) -> (string -> Uint63.t Soma_handles.promise) -> (string list ->
      Uint63.t Soma_handles.promise) -> string -> string list -> string list ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val file_inspection :
      (unit, (string -> string -> node) -> io -> out -> node file_effects)
      Soma_effect.callback

    val file :
      (unit, node file_effects -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val yes :
      (unit, line_effects -> (string -> unit Soma_handles.promise) ->
      line_literals -> string list -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val returned : 'a1 -> 'a1

    val body :
      ((io -> string list -> (unit -> string Soma_handles.promise) -> out ->
      Uint63.t Soma_handles.promise) -> (io -> string -> (unit -> string
      Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise) -> io ->
      string list -> (unit -> string Soma_handles.promise) -> out -> Uint63.t
      Soma_handles.promise) Soma_effect.entry

    val soma_main :
      unit -> ((io -> string list -> (unit -> string Soma_handles.promise) -> out
      -> Uint63.t Soma_handles.promise) -> (io -> string -> (unit -> string
      Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise) -> io ->
      string list -> (unit -> string Soma_handles.promise) -> out -> Uint63.t
      Soma_handles.promise) Soma_effect.entry

  end = struct
    module Shell_command_dispatch_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native shell_io_native.build_io *)
      let soma_native_7368656c6c5f696f5f6e6174697665_6275696c645f696f : ((Uint63.t -> Uint63.t -> string Soma_handles.promise) * ((Uint63.t -> string -> unit Soma_handles.promise) * ((((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state) * ((Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t) * (((Uint63.t * Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.channel) list) * ((bool) * (Soma_callable_9d7f0cdb1310f9a6653d207012044d9cb46f23ac776d90f621297c15998cfc80.t option))))))) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, a6)))))) -> ({ Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.read = a0; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.write = a1; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.state = a2; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.action = a3; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.channels = a4; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.piped = a5; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.spawn = a6 } : Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io)

      (* native shell_io_native.initial_state *)
      let soma_native_7368656c6c5f696f5f6e6174697665_696e697469616c5f7374617465 : (unit) -> (string -> (string * string) list -> ((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state) =
        fun a0 -> Shell_state.initial

      (* native shell_io_native.label_io_factory *)
      let soma_native_7368656c6c5f696f5f6e6174697665_6c6162656c5f696f5f666163746f7279 : ((Soma_callable_9d7f0cdb1310f9a6653d207012044d9cb46f23ac776d90f621297c15998cfc80.t option, ((Uint63.t -> Uint63.t -> string Soma_handles.promise), ((Uint63.t -> string -> unit Soma_handles.promise), (string, ((string * string) list, (Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t, (unit, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) -> (Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t) =
        fun a0 -> (fun ?spawn:value0 -> let tail0 = a0 value0 in (fun ~read:value1 -> let tail1 = tail0 value1 in (fun ~write:value2 -> let tail2 = tail1 value2 in (fun ~cwd:value3 -> let tail3 = tail2 value3 in (fun ~env:value4 -> let tail4 = tail3 value4 in (fun ~action:value5 -> let tail5 = tail4 value5 in tail5))))))

      (* native shell_command_dispatch_primitives.external *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65787465726e616c : (unit) -> (Soma_callable_5d4074fd380539f367d3b9be6cfcb04c6b1c34ca766c5d98f7d2d2a0fe02b9aa.t -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) =
        fun a0 -> fun receiver value0 value1 value2 value3 -> receiver value0 value1 ~stdin:value2 value3

      (* native shell_command_dispatch_primitives.printf_format *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e74665f666f726d6174 : (unit) -> (string -> string list -> (string * string list)) =
        fun a0 -> printf_format

      (* native shell_command_dispatch_primitives.read_directory *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f6469726563746f7279 : (unit) -> (((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state -> string) =
        fun a0 -> State.read_directory

      (* native shell_command_dispatch_primitives.dirname *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726e616d65 : (unit) -> ((Shell_utilities.strings -> string -> string) -> Shell_utilities.strings -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_utilities.run_dirname

      (* native shell_command_dispatch_primitives.context_for *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e746578745f666f72 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out, string -> unit Soma_handles.promise, unit -> string Soma_handles.promise, Shell_command_envelope_native.nested_run, Cmd.ctx, (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io * Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out)) Shell_command_envelope.contexts -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Cmd.ctx) =
        fun a0 -> Shell_command_envelope_native.context_with

      (* native shell_command_dispatch_primitives.timeout_record *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d656f75745f7265636f7264 : (unit) -> ((string -> Uint63.t) -> (Uint63.t -> string -> string) -> ((char -> bool) -> string -> bool) -> (string list -> Uint63.t Soma_handles.promise) -> (unit -> Uint63.t Soma_handles.promise) -> Shell_clock.timeout_effects) =
        fun a0 -> (fun p0 p1 p2 p3 p4 -> ({ Shell_clock.timeout_size = p0; Shell_clock.drop = p1; Shell_clock.all = p2; Shell_clock.delegate = p3; Shell_clock.missing = p4 } : Shell_clock.timeout_effects))

      (* native shell_command_dispatch_primitives.echo_to *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6563686f5f746f : (unit) -> ((Shell_utilities.strings -> (string -> (string * bool)) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) -> Shell_utilities.strings -> (string -> (string * bool)) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_command_tools.echo_to

      (* native shell_command_dispatch_primitives.no_input *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e6f5f696e707574 : (unit) -> (unit -> string Soma_handles.promise) =
        fun a0 -> Cmd.no_input

      (* native shell_command_dispatch_primitives.set_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7365745f636f6d6d616e64 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> set_command

      (* native shell_command_dispatch_primitives.consumable *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e73756d61626c65 : (unit) -> (((unit -> string Soma_handles.promise) * string option Soma_handles.reference) list Soma_handles.reference) =
        fun a0 -> consumable

      (* native shell_command_dispatch_primitives.sleep_ns *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736c6565705f6e73 : (unit) -> (Int64.t -> unit Soma_handles.promise) =
        fun a0 -> Mirage_sleep.ns

      (* native shell_command_dispatch_primitives.path_effects *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f65666665637473 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> (Vfs.node) Shell_scope.path_effects) =
        fun a0 -> scope_path_effects

      (* native shell_command_dispatch_primitives.hostname *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_686f73746e616d65 : (unit) -> (Shell_clock.compatibility) =
        fun a0 -> Shell_clock.Hostname

      (* native shell_command_dispatch_primitives.read_path *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f70617468 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> (string, string) result Soma_handles.promise) =
        fun a0 -> read_path

      (* native shell_command_dispatch_primitives.zero_float *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7a65726f5f666c6f6174 : (unit) -> (float) =
        fun a0 -> (0.)

      (* native shell_command_dispatch_primitives.make_node *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d616b655f6e6f6465 : (unit) -> (Vfs.kind -> Uint63.t -> Vfs.node) =
        fun a0 -> Vfs.mk

      (* native shell_command_dispatch_primitives.lookup_effects *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c6f6f6b75705f65666665637473 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (string -> string option) -> ((string * (string Soma_handles.reference) Shell_parser.command) list, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out) Shell_lookup.effects) =
        fun a0 -> lookup_effects

      (* native shell_command_dispatch_primitives.flow_break *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_666c6f775f627265616b : (unit) -> (string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_state_builtins.break_command

      (* native shell_command_dispatch_primitives.mode_effects *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d6f64655f65666665637473 : (unit) -> ((Vfs.node) Shell_chmod.mode_effects) =
        fun a0 -> mode_effects

      (* native shell_command_dispatch_primitives.different *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_646966666572656e74 : 'a. (unit) -> ('a -> 'a -> bool) =
        fun a0 -> Stdlib.( <> )

      (* native shell_command_dispatch_primitives.integer *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696e7465676572 : (unit) -> (float -> Uint63.t) =
        fun a0 -> Stdlib.int_of_float

      (* native shell_command_dispatch_primitives.directory_listing *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f72795f6c697374696e67 : (unit) -> ((Vfs.node -> string) -> (float -> string) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (Vfs.node, float, bool Soma_handles.reference) Shell_ls.runtime) =
        fun a0 -> Shell_inspection_provider.directory_listing

      (* native shell_command_dispatch_primitives.line_texts *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c696e655f7465787473 : (unit) -> (unit -> Shell_lines.literals) =
        fun a0 -> lines_literals

      (* native shell_command_dispatch_primitives.flow_continue *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_666c6f775f636f6e74696e7565 : (unit) -> (string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_state_builtins.continue_command

      (* native shell_command_dispatch_primitives.path_lookup *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f6c6f6f6b7570 : (unit) -> ((Vfs.node) Shell_scope.path_effects -> string -> string option) =
        fun a0 -> Shell_scope.path_lookup

      (* native shell_command_dispatch_primitives.read_clock *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f636c6f636b : (unit) -> ((unit -> float) Soma_handles.reference -> unit -> float) =
        fun a0 -> Stdlib.( ! )

      (* native shell_command_dispatch_primitives.time_record *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d655f7265636f7264 : (unit) -> ((unit -> float) -> (float -> float -> float) -> (float -> string) -> (string -> unit Soma_handles.promise) -> (float) Shell_clock.time_finish) =
        fun a0 -> (fun p0 p1 p2 p3 -> ({ Shell_clock.now = p0; Shell_clock.subtract = p1; Shell_clock.render = p2; Shell_clock.emit = p3 } : (float) Shell_clock.time_finish))

      (* native shell_command_dispatch_primitives.script_exit *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7363726970745f65786974 : (unit) -> ((unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Uint63.t Soma_handles.promise) =
        fun a0 -> script_exit

      (* native shell_command_dispatch_primitives.clock_texts *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636c6f636b5f7465787473 : (unit) -> (unit -> Shell_clock.text_pool) =
        fun a0 -> clock_texts

      (* native shell_command_dispatch_primitives.export_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6578706f72745f636f6d6d616e64 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> export_command

      (* native shell_command_dispatch_primitives.mutation_effects *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d75746174696f6e5f65666665637473 : (unit) -> ((string -> string -> Vfs.node option) -> (string -> string -> (Vfs.node * string)) -> (string -> string) -> (Soma_handles.exception_value -> bool) -> (Uint63.t -> (string, Vfs.node) Soma_effect.table) -> ((string, Vfs.node) Soma_effect.table -> Uint63.t -> Vfs.node) -> (string -> string -> unit Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (Vfs.node, (string, Vfs.node) Soma_effect.table, float) Shell_mutation.effects) =
        fun a0 -> Shell_mutation_provider.make

      (* native shell_command_dispatch_primitives.substring *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737562737472696e67 : (unit) -> (string -> Uint63.t -> Uint63.t -> string) =
        fun a0 -> String.sub

      (* native shell_command_dispatch_primitives.minute_divide *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d696e7574655f646976696465 : (unit) -> (float) =
        fun a0 -> (60.)

      (* native shell_command_dispatch_primitives.arithmetic *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_61726974686d65746963 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> Uint63.t) =
        fun a0 -> arith_io

      (* native shell_command_dispatch_primitives.builtins *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6275696c74696e73 : (unit) -> (string list) =
        fun a0 -> builtins

      (* native shell_command_dispatch_primitives.make_directory *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d616b655f6469726563746f7279 : (unit) -> (Shell_mutation.operation) =
        fun a0 -> Shell_mutation.Make_directory

      (* native shell_command_dispatch_primitives.permissions *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7065726d697373696f6e73 : (unit) -> (Vfs.node -> string) =
        fun a0 -> perm_bits

      (* native shell_command_dispatch_primitives.directory_kind *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f72795f6b696e64 : ((string, Vfs.node) Soma_effect.table) -> (Vfs.kind) =
        fun a0 -> Vfs.Dir a0

      (* native shell_command_dispatch_primitives.jj *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6a6a : (unit) -> (string list -> string) =
        fun a0 -> jj_for_git

      (* native shell_command_dispatch_primitives.ls *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c73 : (unit) -> ((Vfs.node, float, bool Soma_handles.reference) Shell_ls.runtime -> (string -> Vfs.node) -> (Soma_handles.exception_value -> bool) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_ls.run

      (* native shell_command_dispatch_primitives.nl *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e6c : (unit) -> (Shell_lines.input_effects -> Shell_lines.output_effects -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_lines.nl

      (* native shell_command_dispatch_primitives.all *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_616c6c : (unit) -> ((char -> bool) -> string -> bool) =
        fun a0 -> String.for_all

      (* native shell_command_dispatch_primitives.bfs *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_626673 : (unit) -> (string list -> (Cmd.ctx) Shell_compat_arguments.arguments_intrinsics -> (unit -> Cmd.ctx) -> string -> string -> string -> (Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_compat_arguments.run_bfs

      (* native shell_command_dispatch_primitives.has *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_686173 : (unit) -> (char list -> char -> bool) =
        fun a0 -> has

      (* native shell_command_dispatch_primitives.map *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d6170 : 'a 'b. (unit) -> (('a -> 'b) -> 'a Soma_handles.promise -> 'b Soma_handles.promise) =
        fun a0 -> Lwt.map

      (* native shell_command_dispatch_primitives.pwd *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_707764 : (unit) -> ((((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state -> string) -> (string -> string -> string) -> string -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_command_tools.pwd_to

      (* native shell_command_dispatch_primitives.tee *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_746565 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Vfs.node, Bytes.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out, unit -> string Soma_handles.promise) Shell_path_io.effects -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> (unit -> string Soma_handles.promise) -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_path_io.tee

      (* native shell_command_dispatch_primitives.yes *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_796573 : (unit) -> (Shell_lines.text_effects -> (string -> unit Soma_handles.promise) -> Shell_lines.literals -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_lines.yes

      (* native shell_command_dispatch_primitives.byte *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_62797465 : (unit) -> (string -> Uint63.t -> char) =
        fun a0 -> String.get

      (* native shell_command_dispatch_primitives.copy *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f7079 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (string -> string) -> (Vfs.node -> Vfs.node) -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_vfs_commands.run_copy

      (* native shell_command_dispatch_primitives.drop *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_64726f70 : (unit) -> (Uint63.t -> string -> string) =
        fun a0 -> Cmd.drop

      (* native shell_command_dispatch_primitives.echo *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6563686f : (unit) -> (Shell_utilities.strings -> (string -> (string * bool)) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_utilities.run_echo

      (* native shell_command_dispatch_primitives.exit *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65786974 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_state_builtins.exit_command

      (* native shell_command_dispatch_primitives.expr *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65787072 : (unit) -> (string list -> (string, string) result) =
        fun a0 -> expr_eval

      (* native shell_command_dispatch_primitives.file *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696c65 : (unit) -> ((Vfs.node) Shell_file.operations -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_file.run

      (* native shell_command_dispatch_primitives.find *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696e64 : (unit) -> (Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Findx.find

      (* native shell_command_dispatch_primitives.grep *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_67726570 : (unit) -> (Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Search.grep

      (* native shell_command_dispatch_primitives.iter *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_69746572 : (unit) -> ((char -> unit) -> string -> unit) =
        fun a0 -> String.iter

      (* native shell_command_dispatch_primitives.keep *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6b656570 : 'a. (unit) -> ('a -> 'a) =
        fun a0 -> Fun.id

      (* native shell_command_dispatch_primitives.link *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c696e6b : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> (string list -> (char list * string list)) -> (char list -> char -> bool) -> (string -> Uint63.t Soma_handles.promise) -> (string list -> Uint63.t Soma_handles.promise) -> string -> string list -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_vfs_commands.run_link

      (* native shell_command_dispatch_primitives.pure *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_70757265 : 'a. (unit) -> ('a -> 'a Soma_handles.promise) =
        fun a0 -> Lwt.return

      (* native shell_command_dispatch_primitives.read *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656164 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> ((unit -> string Soma_handles.promise) * string option Soma_handles.reference) list Soma_handles.reference -> (unit -> string Soma_handles.promise) -> (Uint63.t -> Soma_effect.text_buffer) -> ((char -> unit) -> string -> unit) -> (Soma_effect.text_buffer -> char -> unit) -> (Soma_effect.text_buffer -> string) -> (string -> string -> unit) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_read_completion.read

      (* native shell_command_dispatch_primitives.stat *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_73746174 : (unit) -> ((Vfs.node, Soma_effect.text_buffer, float) Shell_stat.effects -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_stat.run

      (* native shell_command_dispatch_primitives.tail *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7461696c : (unit) -> (string list -> string list) =
        fun a0 -> List.tl

      (* native shell_command_dispatch_primitives.time *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d65 : (unit) -> ((unit -> float) -> (string list -> Uint63.t Soma_handles.promise) -> (float) Shell_clock.time_finish -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_clock.time

      (* native shell_command_dispatch_primitives.trap *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74726170 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> trap_builtin

      (* native shell_command_dispatch_primitives.wide *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77696465 : (unit) -> (float -> Int64.t) =
        fun a0 -> Int64.of_float

      (* native shell_command_dispatch_primitives.ls_time *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c735f74696d65 : (unit) -> (float -> string) =
        fun a0 -> Findx.ls_time

      (* native shell_command_dispatch_primitives.chmod *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_63686d6f64 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (Vfs.node) Shell_chmod.mode_effects -> (string list -> (char list * string list)) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_vfs_commands.run_chmod

      (* native shell_command_dispatch_primitives.clock *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636c6f636b : (unit) -> ((unit -> float) Soma_handles.reference) =
        fun a0 -> Vfs.now

      (* native shell_command_dispatch_primitives.enter *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_656e746572 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Vfs.node) Shell_command_envelope.name_effects -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Shell_command_envelope.entry) =
        fun a0 -> Shell_command_envelope.enter_with

      (* native shell_command_dispatch_primitives.inbox *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696e626f78 : (unit) -> (Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Pinbox.run

      (* native shell_command_dispatch_primitives.index *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696e646578 : (unit) -> (string -> char -> Uint63.t option) =
        fun a0 -> String.index_opt

      (* native shell_command_dispatch_primitives.lines *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c696e6573 : (unit) -> (Shell_lines.text_effects) =
        fun a0 -> lines_text_effects

      (* native shell_command_dispatch_primitives.nproc *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e70726f63 : (unit) -> (Shell_clock.compatibility) =
        fun a0 -> Shell_clock.Nproc

      (* native shell_command_dispatch_primitives.patch *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7061746368 : (unit) -> ((Vfs.node, string Soma_effect.vector) Shell_patch.effects -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_patch.command

      (* native shell_command_dispatch_primitives.shift *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7368696674 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> shift_builtin

      (* native shell_command_dispatch_primitives.sleep *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736c656570 : (unit) -> ((float) Shell_clock.sleep_effects -> float -> (float -> Int64.t) -> (Int64.t -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_clock.sleep

      (* native shell_command_dispatch_primitives.strip *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7374726970 : (unit) -> (Shell_utilities.strings -> string -> string) =
        fun a0 -> Shell_utilities.strip_factory

      (* native shell_command_dispatch_primitives.maximum *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d6178696d756d : (unit) -> (Uint63.t) =
        fun a0 -> Stdlib.max_int

      (* native shell_command_dispatch_primitives.tools *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_746f6f6c73 : (unit) -> ((unit -> Uint63.t Soma_handles.promise) -> Shell_command.builtin_kind -> (unit -> Cmd.ctx) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> fixed_tools

      (* native shell_command_dispatch_primitives.touch *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_746f756368 : (unit) -> (Shell_mutation.operation) =
        fun a0 -> Shell_mutation.Touch

      (* native shell_command_dispatch_primitives.ugrep *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7567726570 : (unit) -> (string list -> (Cmd.ctx) Shell_compat_arguments.arguments_intrinsics -> (unit -> Cmd.ctx) -> string -> string -> string -> (Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_compat_arguments.run_ugrep

      (* native shell_command_dispatch_primitives.uname *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_756e616d65 : (unit) -> (Shell_clock.compatibility) =
        fun a0 -> Shell_clock.Uname

      (* native shell_command_dispatch_primitives.unset *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_756e736574 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> unset_builtin

      (* native shell_command_dispatch_primitives.which *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7768696368 : (unit) -> (((string * (string Soma_handles.reference) Shell_parser.command) list, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out) Shell_lookup.effects -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_lookup.which_command

      (* native shell_command_dispatch_primitives.shell_builtins *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7368656c6c5f6275696c74696e73 : (unit) -> (string list) =
        fun a0 -> shell_builtins

      (* native shell_command_dispatch_primitives.checksum_route *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636865636b73756d5f726f757465 : (unit) -> (string list -> (Cmd.ctx) Shell_compat_arguments.arguments_intrinsics -> (unit -> Cmd.ctx) -> string -> (string -> Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_compat_arguments.run_checksum

      (* native shell_command_dispatch_primitives.predicate_native *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072656469636174655f6e6174697665 : (unit) -> (Soma_callable_166430040692762d10066f9bd5e8c30dda1228f5fb3c4aa52823191b8a8ab487.t) =
        fun a0 -> test_eval

      (* native shell_command_dispatch_primitives.identity *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6964656e74697479 : (unit) -> (Shell_clock.compatibility) =
        fun a0 -> Shell_clock.Id

      (* native shell_command_dispatch_primitives.render_time *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656e6465725f74696d65 : (unit) -> (Uint63.t -> float -> string) =
        fun a0 -> (fun value0 value1 -> Printf.sprintf "\nreal\t%dm%.3fs\nuser\t0m0.000s\nsys\t0m0.000s\n" value0 value1)

      (* native shell_command_dispatch_primitives.string_table *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737472696e675f7461626c65 : (Uint63.t) -> ((string, Vfs.node) Soma_effect.table) =
        fun a0 -> Hashtbl.create a0

      (* native shell_command_dispatch_primitives.source_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736f757263655f636f6d6d616e64 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> source_command

      (* native shell_command_dispatch_primitives.strftime *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7374726674696d65 : (unit) -> (string -> float -> string) =
        fun a0 -> Textutil.strftime

      (* native shell_command_dispatch_primitives.predicate *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_707265646963617465 : (unit) -> (Soma_callable_166430040692762d10066f9bd5e8c30dda1228f5fb3c4aa52823191b8a8ab487.t -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> bool -> (string * string) list -> (bool, string) result) =
        fun a0 -> fun receiver value0 value1 value2 -> receiver value0 ~dbl:value1 value2

      (* native shell_command_dispatch_primitives.flow_return *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_666c6f775f72657475726e : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_state_builtins.return_command

      (* native shell_command_dispatch_primitives.subshell *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7375627368656c6c : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Uint63.t Soma_handles.promise) =
        fun a0 -> subshell

      (* native shell_command_dispatch_primitives.subtract *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7375627472616374 : (unit) -> (float -> float -> float) =
        fun a0 -> Stdlib.( -. )

      (* native shell_command_dispatch_primitives.basename *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_626173656e616d65 : (unit) -> ((Shell_utilities.strings -> string -> string) -> Shell_utilities.strings -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_utilities.run_basename

      (* native shell_command_dispatch_primitives.type_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_747970655f636f6d6d616e64 : (unit) -> (((string * (string Soma_handles.reference) Shell_parser.command) list, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out) Shell_lookup.effects -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_lookup.type_command

      (* native shell_command_dispatch_primitives.path_io *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f696f : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Vfs.node, Bytes.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out, unit -> string Soma_handles.promise) Shell_path_io.effects) =
        fun a0 -> path_io_native

      (* native shell_command_dispatch_primitives.path_to *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f746f : (unit) -> (((Shell_utilities.strings -> string -> string) -> Shell_utilities.strings -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) -> (Shell_utilities.strings -> string -> string) -> Shell_utilities.strings -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_command_tools.path_to

      (* native shell_command_dispatch_primitives.timeout_missing *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d656f75745f6d697373696e67 : (Shell_clock.text_pool) -> (string) =
        fun a0 -> a0.Shell_clock.timeout_missing

      (* native shell_command_dispatch_primitives.resolve_native *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7265736f6c76655f6e6174697665 : (unit) -> (Soma_callable_fac4d25cc14ba9f3d4ae467cb1a9b376d760bd65c062e15cf28f91e5ba3a45f2.t) =
        fun a0 -> Vfs.resolve

      (* native shell_command_dispatch_primitives.checksum *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636865636b73756d : (unit) -> (string -> Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Textutil.checksum

      (* native shell_command_dispatch_primitives.file_inspection *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696c655f696e7370656374696f6e : (unit) -> ((string -> string -> Vfs.node) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (Vfs.node) Shell_file.operations) =
        fun a0 -> Shell_inspection_provider.file_inspection

      (* native shell_command_dispatch_primitives.append *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_617070656e64 : (unit) -> (string -> string -> string) =
        fun a0 -> Stdlib.( ^ )

      (* native shell_command_dispatch_primitives.borrow *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_626f72726f77 : 'a 'b. (unit) -> (('a, 'b) Soma_effect.callback -> 'a -> 'b) =
        fun a0 -> Fun.id

      (* native shell_command_dispatch_primitives.read_fd *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f6664 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Uint63.t -> Uint63.t -> string Soma_handles.promise) =
        fun a0 -> read_fd

      (* native shell_command_dispatch_primitives.buffer *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_627566666572 : (unit) -> (Uint63.t -> Soma_effect.text_buffer) =
        fun a0 -> Buffer.create

      (* native shell_command_dispatch_primitives.compat *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6d706174 : (unit) -> ((Cmd.ctx) Shell_compat_arguments.arguments_intrinsics) =
        fun a0 -> Shell_compat_arguments_native.native

      (* native shell_command_dispatch_primitives.concat *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e636174 : (unit) -> (string -> string list -> string) =
        fun a0 -> String.concat

      (* native shell_command_dispatch_primitives.resolve *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7265736f6c7665 : (unit) -> (Soma_callable_fac4d25cc14ba9f3d4ae467cb1a9b376d760bd65c062e15cf28f91e5ba3a45f2.t -> bool option -> Uint63.t option -> string -> string -> (Vfs.node * string)) =
        fun a0 -> fun receiver value0 value1 value2 value3 -> receiver ?follow:value0 ?depth:value1 ~cwd:value2 value3

      (* native shell_command_dispatch_primitives.divide *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_646976696465 : (unit) -> (float -> float -> float) =
        fun a0 -> Stdlib.( /. )

      (* native shell_command_dispatch_primitives.escape *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_657363617065 : (unit) -> (string -> (string * bool)) =
        fun a0 -> echo_escapes

      (* native shell_command_dispatch_primitives.filter *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696c746572 : (unit) -> ((string -> bool) -> string list -> string list) =
        fun a0 -> List.filter

      (* native shell_command_dispatch_primitives.remainder *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656d61696e646572 : (unit) -> (float -> float -> float) =
        fun a0 -> Float.rem

      (* native shell_command_dispatch_primitives.opt_flags *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6f70745f666c616773 : (unit) -> (string list -> (char list * string list)) =
        fun a0 -> opt_flags

      (* native shell_command_dispatch_primitives.launch *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c61756e6368 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> (unit -> string Soma_handles.promise) -> (string -> (string, string) result Soma_handles.promise) -> (Uint63.t -> Uint63.t -> string Soma_handles.promise) -> ((unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Uint63.t Soma_handles.promise) -> ((unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Uint63.t Soma_handles.promise) -> (string -> ((unit -> string Soma_handles.promise) * Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out) -> Uint63.t Soma_handles.promise) -> (Uint63.t -> Soma_effect.text_buffer) -> (string -> char -> Uint63.t option) -> (string -> Uint63.t -> Uint63.t -> string) -> (Soma_effect.text_buffer -> string -> unit) -> (Soma_effect.text_buffer -> string) -> string -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_launch_provider.run

      (* native shell_command_dispatch_primitives.length *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c656e677468 : (unit) -> (string -> Uint63.t) =
        fun a0 -> String.length

      (* native shell_command_dispatch_primitives.lookup *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c6f6f6b7570 : (unit) -> (Soma_callable_0235ceecb0a5ef22ae54e55cf1684dd51fffefcd213f675ee366eadd563fd9c8.t -> bool option -> string -> string -> Vfs.node option) =
        fun a0 -> fun receiver value0 value1 value2 -> receiver ?follow:value0 ~cwd:value1 value2

      (* native shell_command_dispatch_primitives.mutate *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d7574617465 : (unit) -> ((Vfs.node, (string, Vfs.node) Soma_effect.table, float) Shell_mutation.effects -> Shell_mutation.operation -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_mutation.run

      (* native shell_command_dispatch_primitives.minute_remainder *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d696e7574655f72656d61696e646572 : (unit) -> (float) =
        fun a0 -> (60.)

      (* native shell_command_dispatch_primitives.parent *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706172656e74 : (unit) -> (Soma_callable_2721edfa759ee05f561fd53a0cd7d3d9cfb19a89a5ac4a757508b93401331f31.t -> string -> string -> (Vfs.node * string)) =
        fun a0 -> fun receiver value0 value1 -> receiver ~cwd:value0 value1

      (* native shell_command_dispatch_primitives.printf *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e7466 : (unit) -> ((string -> string list -> (string * string list)) -> (string -> string -> unit) -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_utilities.run_printf

      (* native shell_command_dispatch_primitives.remove *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656d6f7665 : (unit) -> (Shell_mutation.operation) =
        fun a0 -> Shell_mutation.Remove

      (* native shell_command_dispatch_primitives.starts *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737461727473 : (unit) -> (string -> string -> bool) =
        fun a0 -> starts_with

      (* native shell_command_dispatch_primitives.stderr *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737464657272 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string -> unit Soma_handles.promise) =
        fun a0 -> (fun (record : Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out) -> record.Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.e)

      (* native shell_command_dispatch_primitives.stdout *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7374646f7574 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string -> unit Soma_handles.promise) =
        fun a0 -> (fun (record : Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out) -> record.Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.o)

      (* native shell_command_dispatch_primitives.whoami *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77686f616d69 : (unit) -> (Shell_clock.compatibility) =
        fun a0 -> Shell_clock.Whoami

      (* native shell_command_dispatch_primitives.assertion *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_617373657274696f6e : ((string) * ((Uint63.t) * (Uint63.t))) -> (Soma_handles.exception_value) =
        fun (a0, (a1, a2)) -> Stdlib.Assert_failure (a0, a1, a2)

      (* native shell_command_dispatch_primitives.printf_to *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e74665f746f : (unit) -> (((string -> string list -> (string * string list)) -> (string -> string -> unit) -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) -> (string -> string list -> (string * string list)) -> (string -> string -> unit) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_command_tools.printf_to

      (* native shell_command_dispatch_primitives.strings *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737472696e6773 : (unit) -> (Shell_utilities.strings) =
        fun a0 -> Shell_utilities.native_strings

      (* native shell_command_dispatch_primitives.absolute *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6162736f6c757465 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> string) =
        fun a0 -> abs

      (* native shell_command_dispatch_primitives.patch_effects *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_70617463685f65666665637473 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (unit -> string Soma_handles.promise) -> (Vfs.node, string Soma_effect.vector) Shell_patch.effects) =
        fun a0 -> patch_effects

      (* native shell_command_dispatch_primitives.timeout *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d656f7574 : (unit) -> (Shell_clock.timeout_effects -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_clock.timeout_command

      (* native shell_command_dispatch_primitives.directory *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f7279 : (unit) -> (((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state -> string) =
        fun a0 -> Shell_state.read_directory

      (* native shell_command_dispatch_primitives.add_char *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6164645f63686172 : (unit) -> (Soma_effect.text_buffer -> char -> unit) =
        fun a0 -> Buffer.add_char

      (* native shell_command_dispatch_primitives.add_text *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6164645f74657874 : (unit) -> (Soma_effect.text_buffer -> string -> unit) =
        fun a0 -> Buffer.add_string

      (* native shell_command_dispatch_primitives.classify *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636c617373696679 : (unit) -> ((unit -> bool) -> string -> string list -> Shell_command.builtin_kind) =
        fun a0 -> Command.classify

      (* native shell_command_dispatch_primitives.set_variable *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7365745f7661726961626c65 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> string -> unit) =
        fun a0 -> set_var

      (* native shell_command_dispatch_primitives.unlines *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_756e6c696e6573 : (unit) -> (string list -> string) =
        fun a0 -> unlines

      (* native shell_command_dispatch_primitives.environment_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_656e7669726f6e6d656e745f636f6d6d616e64 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> environment_command

      (* native shell_command_dispatch_primitives.stat_inspection *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737461745f696e7370656374696f6e : (unit) -> ((bool -> string -> string -> Vfs.node) -> (string -> float -> string) -> (Vfs.node -> string) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (Vfs.node, Soma_effect.text_buffer, float) Shell_stat.effects) =
        fun a0 -> Shell_inspection_provider.stat_inspection

      (* native shell_command_dispatch_primitives.compatibility_output *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6d7061746962696c6974795f6f7574707574 : (unit) -> ((string -> unit Soma_handles.promise) -> Shell_clock.text_pool -> Shell_clock.compatibility -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_clock.compatibility_output

      (* native shell_command_dispatch_primitives.sleep_effects *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736c6565705f65666665637473 : (unit) -> ((float) Shell_clock.sleep_effects) =
        fun a0 -> sleep_clock_effects

      (* native shell_command_dispatch_primitives.prefixed *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072656669786564 : (unit) -> (string list -> (Cmd.ctx) Shell_compat_arguments.arguments_intrinsics -> (unit -> Cmd.ctx) -> string -> (Cmd.ctx -> string list -> Uint63.t Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_compat_arguments.run_prefixed

      (* native shell_command_dispatch_primitives.wrapper *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77726170706572 : (unit) -> (string) =
        fun a0 -> grok_wrapper

      (* native shell_command_dispatch_primitives.directory_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f72795f636f6d6d616e64 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> directory_command

      (* native shell_command_dispatch_primitives.contexts_value *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e74657874735f76616c7565 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out, string -> unit Soma_handles.promise, unit -> string Soma_handles.promise, Shell_command_envelope_native.nested_run, Cmd.ctx, (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io * Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out)) Shell_command_envelope.contexts) =
        fun a0 -> command_context_native

      (* native shell_command_dispatch_primitives.copy_node *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f70795f6e6f6465 : (unit) -> (Vfs.node -> Vfs.node) =
        fun a0 -> copy_node

      (* native shell_command_dispatch_primitives.io_state *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696f5f7374617465 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> ((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state) =
        fun a0 -> (fun (record : Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) -> record.Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.state)

      (* native shell_command_dispatch_primitives.parent_native *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706172656e745f6e6174697665 : (unit) -> (Soma_callable_2721edfa759ee05f561fd53a0cd7d3d9cfb19a89a5ac4a757508b93401331f31.t) =
        fun a0 -> Vfs.parent

      (* native shell_command_dispatch_primitives.names_value *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e616d65735f76616c7565 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Vfs.node) Shell_command_envelope.name_effects) =
        fun a0 -> command_name_native

      (* native shell_command_dispatch_primitives.write_path *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77726974655f70617468 : (unit) -> (Soma_callable_09d1621487fd79db17fd539c6a7dcffbac749df4be83010f3678ce22e38b72c3.t -> bool option -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string -> string -> unit Soma_handles.promise) =
        fun a0 -> fun receiver value0 value1 value2 value3 -> receiver ?append:value0 value1 value2 value3

      (* native shell_command_dispatch_primitives.nl_route *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e6c5f726f757465 : (unit) -> ((Shell_lines.input_effects -> Shell_lines.output_effects -> string list -> Uint63.t Soma_handles.promise) -> (string -> bool) -> (string -> Uint63.t -> char) -> ((string -> bool) -> string list -> string list) -> (unit -> string Soma_handles.promise) -> (string -> (string, string) result Soma_handles.promise) -> Shell_lines.text_effects -> Shell_lines.literals -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_command_tools.nl_route

      (* native shell_command_dispatch_primitives.complete *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6d706c657465 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> string list -> (string -> string -> bool) -> (string list -> string) -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_read_completion.complete

      (* native shell_command_dispatch_primitives.write_native *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77726974655f6e6174697665 : (unit) -> (Soma_callable_09d1621487fd79db17fd539c6a7dcffbac749df4be83010f3678ce22e38b72c3.t) =
        fun a0 -> write_path

      (* native shell_command_dispatch_primitives.contents *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e74656e7473 : (unit) -> (Soma_effect.text_buffer -> string) =
        fun a0 -> Buffer.contents

      (* native shell_command_dispatch_primitives.realpath *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7265616c70617468 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Shell_vfs_commands.core_paths -> Uint63.t -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_vfs_commands.run_realpath

      (* native shell_command_dispatch_primitives.external_native *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65787465726e616c5f6e6174697665 : (unit) -> (Soma_callable_5d4074fd380539f367d3b9be6cfcb04c6b1c34ca766c5d98f7d2d2a0fe02b9aa.t) =
        fun a0 -> external_

      (* native shell_command_dispatch_primitives.printenv_command *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e74656e765f636f6d6d616e64 : (unit) -> ((Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> Uint63.t Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> (unit -> string Soma_handles.promise) -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> printenv_command

      (* native shell_command_dispatch_primitives.lookup_native *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c6f6f6b75705f6e6174697665 : (unit) -> (Soma_callable_0235ceecb0a5ef22ae54e55cf1684dd51fffefcd213f675ee366eadd563fd9c8.t) =
        fun a0 -> Vfs.lookup

      (* native shell_command_dispatch_primitives.checked *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636865636b6564 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out -> (bool -> (string * string) list -> (bool, string) result) -> (string list -> (string, string) result) -> (string -> string list -> string) -> (string -> Uint63.t) -> Shell_command.builtin_kind -> string -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell_checked_commands.run

      (* native shell_command_dispatch_primitives.path_core *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f636f7265 : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> Shell_vfs_commands.core_paths) =
        fun a0 -> path_core

      (* native shell_command_dispatch_primitives.vfs_fault *)
      let soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7666735f6661756c74 : (Soma_handles.exception_value) -> (bool) =
        fun a0 -> match a0 with Vfs.Err p0 -> true | _ -> false

    end
    (* Generated from soma/shell_command_dispatch.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end

    (** val fst : ('a1 * 'a2) -> 'a1 **)

    let fst = function
    | (x, _) -> x


    let __soma_brand_list = object end


    let __soma_brand_buffer = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_result = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end


    let __soma_brand_builtin_kind = object end

    type 's command = 's Shell_parser.command

    type 'c shell_state = 'c Shell_state.shell_state

    type io =
      Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io

    type out =
      Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.out


    let __soma_brand_entry0 = object end

    type builtin =
      Soma_enum_b2156c4ecd20a12af45404fb3ee7e1403d3e5fdfdf0611a2dac9dcc98a3ce995.t

    type context = Cmd.ctx

    type node = Vfs.node

    type kind = Vfs.kind

    type scalar = float

    type time_word = Int64.t

    type envelope =
      Soma_enum_31209790beca19b83802774e81eb9dae4e3e57486581716179f15c9c87dfae0e.t

    type ('i, 'n) names = ('i, 'n) Shell_command_envelope.name_effects

    type ('i, 'o, 'w, 'u, 'r, 'c, 'd) contexts =
      ('i, 'o, 'w, 'u, 'r, 'c, 'd) Shell_command_envelope.contexts

    type nested = Shell_command_envelope_native.nested_run

    type 'n paths = 'n Shell_scope.path_effects

    type utility_strings = Shell_utilities.strings

    type line_effects = Shell_lines.text_effects

    type line_literals = Shell_lines.literals

    type ('i, 'n, 'b, 'o, 'u) path_io_type =
      ('i, 'n, 'b, 'o, 'u) Shell_path_io.effects

    type ('n, 'h, 'm) mutation_effects_type = ('n, 'h, 'm) Shell_mutation.effects

    type mutation = Shell_mutation.operation

    type ('n, 'f, 'c) listing = ('n, 'f, 'c) Shell_ls.runtime

    type compatibility = Shell_clock.compatibility

    type texts = Shell_clock.text_pool

    type 'f sleep_effects_type = 'f Shell_clock.sleep_effects

    type timeout_effects = Shell_clock.timeout_effects

    type 'f time_effects = 'f Shell_clock.time_finish

    type 'c compat_strings = 'c Shell_compat_arguments.arguments_intrinsics

    type 'n modes = 'n Shell_chmod.mode_effects

    type core_paths = Shell_vfs_commands.core_paths

    type ('n, 'q) patch_effects_type = ('n, 'q) Shell_patch.effects

    type ('n, 'b, 't) stat_effects = ('n, 'b, 't) Shell_stat.effects

    type 'n file_effects = 'n Shell_file.operations

    (** val stdout :
        (unit, out -> string -> unit Soma_handles.promise) Soma_effect.callback **)

    let stdout = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7374646f7574

    (** val stderr :
        (unit, out -> string -> unit Soma_handles.promise) Soma_effect.callback **)

    let stderr = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737464657272

    (** val io_state :
        (unit, io -> string Soma_handles.reference command shell_state)
        Soma_effect.callback **)

    let io_state = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696f5f7374617465

    (** val directory :
        (unit, string Soma_handles.reference command shell_state -> string)
        Soma_effect.callback **)

    let directory = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f7279

    (** val pure :
        (unit, 'a1 -> 'a1 Soma_handles.promise) Soma_effect.callback **)

    let pure = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_70757265

    (** val map :
        (unit, ('a1 -> 'a2) -> 'a1 Soma_handles.promise -> 'a2
        Soma_handles.promise) Soma_effect.callback **)

    let map = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d6170

    (** val different : (unit, 'a1 -> 'a1 -> bool) Soma_effect.callback **)

    let different = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_646966666572656e74

    (** val borrow :
        (unit, ('a1, 'a2) Soma_effect.callback -> 'a1 -> 'a2) Soma_effect.callback **)

    let borrow = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_626f72726f77

    (** val length : (unit, string -> Uint63.t) Soma_effect.callback **)

    let length = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c656e677468

    (** val byte : (unit, string -> Uint63.t -> char) Soma_effect.callback **)

    let byte = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_62797465

    (** val concat :
        (unit, string -> string list -> string) Soma_effect.callback **)

    let concat = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e636174

    (** val append : (unit, string -> string -> string) Soma_effect.callback **)

    let append = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_617070656e64

    (** val tail : (unit, string list -> string list) Soma_effect.callback **)

    let tail = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7461696c

    (** val filter :
        (unit, (string -> bool) -> string list -> string list)
        Soma_effect.callback **)

    let filter = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696c746572

    (** val all :
        (unit, (char -> bool) -> string -> bool) Soma_effect.callback **)

    let all = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_616c6c

    (** val drop : (unit, Uint63.t -> string -> string) Soma_effect.callback **)

    let drop = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_64726f70

    (** val buffer0 :
        (unit, Uint63.t -> Soma_effect.text_buffer) Soma_effect.callback **)

    let buffer0 = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_627566666572

    (** val iter :
        (unit, (char -> unit) -> string -> unit) Soma_effect.callback **)

    let iter = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_69746572

    (** val add_char :
        (unit, Soma_effect.text_buffer -> char -> unit) Soma_effect.callback **)

    let add_char = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6164645f63686172

    (** val add_text :
        (unit, Soma_effect.text_buffer -> string -> unit) Soma_effect.callback **)

    let add_text = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6164645f74657874

    (** val contents :
        (unit, Soma_effect.text_buffer -> string) Soma_effect.callback **)

    let contents = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e74656e7473

    (** val index :
        (unit, string -> char -> Uint63.t option) Soma_effect.callback **)

    let index = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696e646578

    (** val substring :
        (unit, string -> Uint63.t -> Uint63.t -> string) Soma_effect.callback **)

    let substring = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737562737472696e67

    (** val string_table :
        (Uint63.t, (string, node) Soma_effect.table) Soma_effect.callback **)

    let string_table = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737472696e675f7461626c65

    (** val make_node : (unit, kind -> Uint63.t -> node) Soma_effect.callback **)

    let make_node = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d616b655f6e6f6465

    (** val directory_kind :
        ((string, node) Soma_effect.table, kind) Soma_effect.callback **)

    let directory_kind = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f72795f6b696e64

    (** val vfs_fault :
        (Soma_handles.exception_value, bool) Soma_effect.callback **)

    let vfs_fault = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7666735f6661756c74

    (** val assertion :
        (string * (Uint63.t * Uint63.t), Soma_handles.exception_value)
        Soma_effect.callback **)

    let assertion = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_617373657274696f6e

    (** val make_directory : (unit, mutation) Soma_effect.callback **)

    let make_directory = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d616b655f6469726563746f7279

    (** val remove : (unit, mutation) Soma_effect.callback **)

    let remove = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656d6f7665

    (** val touch : (unit, mutation) Soma_effect.callback **)

    let touch = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_746f756368

    (** val uname : (unit, compatibility) Soma_effect.callback **)

    let uname = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_756e616d65

    (** val whoami : (unit, compatibility) Soma_effect.callback **)

    let whoami = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77686f616d69

    (** val hostname : (unit, compatibility) Soma_effect.callback **)

    let hostname = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_686f73746e616d65

    (** val nproc : (unit, compatibility) Soma_effect.callback **)

    let nproc = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e70726f63

    (** val identity : (unit, compatibility) Soma_effect.callback **)

    let identity = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6964656e74697479

    (** val zero_float : (unit, scalar) Soma_effect.callback **)

    let zero_float = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7a65726f5f666c6f6174

    (** val minute_divide : (unit, scalar) Soma_effect.callback **)

    let minute_divide = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d696e7574655f646976696465

    (** val minute_remainder : (unit, scalar) Soma_effect.callback **)

    let minute_remainder = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d696e7574655f72656d61696e646572

    (** val integer : (unit, scalar -> Uint63.t) Soma_effect.callback **)

    let integer = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696e7465676572

    (** val subtract : (unit, scalar -> scalar -> scalar) Soma_effect.callback **)

    let subtract = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7375627472616374

    (** val divide : (unit, scalar -> scalar -> scalar) Soma_effect.callback **)

    let divide = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_646976696465

    (** val remainder :
        (unit, scalar -> scalar -> scalar) Soma_effect.callback **)

    let remainder = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656d61696e646572

    (** val render_time :
        (unit, Uint63.t -> scalar -> string) Soma_effect.callback **)

    let render_time = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656e6465725f74696d65

    (** val wide : (unit, scalar -> time_word) Soma_effect.callback **)

    let wide = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77696465

    (** val sleep_ns :
        (unit, time_word -> unit Soma_handles.promise) Soma_effect.callback **)

    let sleep_ns = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736c6565705f6e73

    (** val clock :
        (unit, (unit -> scalar) Soma_handles.reference) Soma_effect.callback **)

    let clock = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636c6f636b

    (** val read_clock :
        (unit, (unit -> scalar) Soma_handles.reference -> unit -> scalar)
        Soma_effect.callback **)

    let read_clock = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f636c6f636b

    (** val maximum : (unit, Uint63.t) Soma_effect.callback **)

    let maximum = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d6178696d756d

    (** val timeout_record :
        (unit, (string -> Uint63.t) -> (Uint63.t -> string -> string) -> ((char
        -> bool) -> string -> bool) -> (string list -> Uint63.t
        Soma_handles.promise) -> (unit -> Uint63.t Soma_handles.promise) ->
        timeout_effects) Soma_effect.callback **)

    let timeout_record = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d656f75745f7265636f7264

    (** val time_record :
        (unit, (unit -> scalar) -> (scalar -> scalar -> scalar) -> (scalar ->
        string) -> (string -> unit Soma_handles.promise) -> scalar time_effects)
        Soma_effect.callback **)

    let time_record = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d655f7265636f7264

    (** val timeout_missing : (texts, string) Soma_effect.callback **)

    let timeout_missing = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d656f75745f6d697373696e67

    type resolve_call =
      Soma_callable_fac4d25cc14ba9f3d4ae467cb1a9b376d760bd65c062e15cf28f91e5ba3a45f2.t

    (** val resolve_native : (unit, resolve_call) Soma_effect.callback **)

    let resolve_native = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7265736f6c76655f6e6174697665

    (** val resolve :
        (unit, resolve_call -> bool option -> Uint63.t option -> string -> string
        -> node * string) Soma_effect.callback **)

    let resolve = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7265736f6c7665

    type lookup_call =
      Soma_callable_0235ceecb0a5ef22ae54e55cf1684dd51fffefcd213f675ee366eadd563fd9c8.t

    (** val lookup_native : (unit, lookup_call) Soma_effect.callback **)

    let lookup_native = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c6f6f6b75705f6e6174697665

    (** val lookup :
        (unit, lookup_call -> bool option -> string -> string -> node option)
        Soma_effect.callback **)

    let lookup = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c6f6f6b7570

    type parent_call =
      Soma_callable_2721edfa759ee05f561fd53a0cd7d3d9cfb19a89a5ac4a757508b93401331f31.t

    (** val parent_native : (unit, parent_call) Soma_effect.callback **)

    let parent_native = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706172656e745f6e6174697665

    (** val parent :
        (unit, parent_call -> string -> string -> node * string)
        Soma_effect.callback **)

    let parent = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706172656e74

    type predicate_call =
      Soma_callable_166430040692762d10066f9bd5e8c30dda1228f5fb3c4aa52823191b8a8ab487.t

    (** val predicate_native : (unit, predicate_call) Soma_effect.callback **)

    let predicate_native = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072656469636174655f6e6174697665

    (** val predicate :
        (unit, predicate_call -> io -> bool -> (string * string) list -> (bool,
        string) Stdlib.result) Soma_effect.callback **)

    let predicate = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_707265646963617465

    type external_call =
      Soma_callable_5d4074fd380539f367d3b9be6cfcb04c6b1c34ca766c5d98f7d2d2a0fe02b9aa.t

    (** val external_native : (unit, external_call) Soma_effect.callback **)

    let external_native = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65787465726e616c5f6e6174697665

    (** val external0 :
        (unit, external_call -> io -> string list -> (unit -> string
        Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let external0 = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65787465726e616c

    (** val names_value : (unit, (io, node) names) Soma_effect.callback **)

    let names_value = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e616d65735f76616c7565

    (** val contexts_value :
        (unit, (io, out, string -> unit Soma_handles.promise, unit -> string
        Soma_handles.promise, nested, context, io * out) contexts)
        Soma_effect.callback **)

    let contexts_value = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e74657874735f76616c7565

    (** val enter :
        (unit, (io, node) names -> io -> string list -> envelope)
        Soma_effect.callback **)

    let enter = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_656e746572

    (** val context_for :
        (unit, (io, out, string -> unit Soma_handles.promise, unit -> string
        Soma_handles.promise, nested, context, io * out) contexts -> (io ->
        string list -> (unit -> string Soma_handles.promise) -> out -> Uint63.t
        Soma_handles.promise) -> io -> (unit -> string Soma_handles.promise) ->
        out -> context) Soma_effect.callback **)

    let context_for = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e746578745f666f72

    (** val path_effects : (unit, io -> node paths) Soma_effect.callback **)

    let path_effects = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f65666665637473

    (** val path_lookup :
        (unit, node paths -> string -> string option) Soma_effect.callback **)

    let path_lookup = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f6c6f6f6b7570

    (** val classify :
        (unit, (unit -> bool) -> string -> string list -> builtin)
        Soma_effect.callback **)

    let classify = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636c617373696679

    (** val jj : (unit, string list -> string) Soma_effect.callback **)

    let jj = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6a6a

    (** val inbox :
        (unit, context -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let inbox = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_696e626f78

    (** val source_command :
        (unit, (io -> string -> (unit -> string Soma_handles.promise) -> out ->
        Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
        Soma_handles.promise) -> out -> string -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let source_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736f757263655f636f6d6d616e64

    (** val export_command :
        (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
        -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
        Soma_handles.promise) -> out -> string -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let export_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6578706f72745f636f6d6d616e64

    (** val set_command :
        (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
        -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
        Soma_handles.promise) -> out -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let set_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7365745f636f6d6d616e64

    (** val environment_command :
        (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
        -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
        Soma_handles.promise) -> out -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let environment_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_656e7669726f6e6d656e745f636f6d6d616e64

    (** val printenv_command :
        (unit, (io -> string list -> (unit -> string Soma_handles.promise) -> out
        -> Uint63.t Soma_handles.promise) -> io -> string list -> (unit -> string
        Soma_handles.promise) -> out -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let printenv_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e74656e765f636f6d6d616e64

    (** val directory_command :
        (unit, io -> string list -> (unit -> string Soma_handles.promise) -> out
        -> string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let directory_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f72795f636f6d6d616e64

    (** val unset :
        (unit, io -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let unset = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_756e736574

    (** val shift :
        (unit, io -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let shift = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7368696674

    (** val trap :
        (unit, io -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let trap = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74726170

    (** val exit :
        (unit, io -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let exit = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65786974

    (** val flow_return :
        (unit, io -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let flow_return = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_666c6f775f72657475726e

    (** val flow_break :
        (unit, string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let flow_break = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_666c6f775f627265616b

    (** val flow_continue :
        (unit, string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let flow_continue = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_666c6f775f636f6e74696e7565

    (** val consumable :
        (unit, ((unit -> string Soma_handles.promise) * string option
        Soma_handles.reference) list Soma_handles.reference) Soma_effect.callback **)

    let consumable = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6e73756d61626c65

    (** val set_variable :
        (unit, io -> string -> string -> unit) Soma_effect.callback **)

    let set_variable = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7365745f7661726961626c65

    (** val read :
        (unit, io -> ((unit -> string Soma_handles.promise) * string option
        Soma_handles.reference) list Soma_handles.reference -> (unit -> string
        Soma_handles.promise) -> (Uint63.t -> Soma_effect.text_buffer) -> ((char
        -> unit) -> string -> unit) -> (Soma_effect.text_buffer -> char -> unit)
        -> (Soma_effect.text_buffer -> string) -> (string -> string -> unit) ->
        string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let read = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_72656164

    (** val expr :
        (unit, string list -> (string, string) Stdlib.result) Soma_effect.callback **)

    let expr = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_65787072

    (** val arithmetic : (unit, io -> string -> Uint63.t) Soma_effect.callback **)

    let arithmetic = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_61726974686d65746963

    (** val checked :
        (unit, out -> (bool -> (string * string) list -> (bool, string)
        Stdlib.result) -> (string list -> (string, string) Stdlib.result) ->
        (string -> string list -> string) -> (string -> Uint63.t) -> builtin ->
        string -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let checked = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636865636b6564

    (** val builtins : (unit, string list) Soma_effect.callback **)

    let builtins = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6275696c74696e73

    (** val shell_builtins : (unit, string list) Soma_effect.callback **)

    let shell_builtins = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7368656c6c5f6275696c74696e73

    (** val starts : (unit, string -> string -> bool) Soma_effect.callback **)

    let starts = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737461727473

    (** val unlines : (unit, string list -> string) Soma_effect.callback **)

    let unlines = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_756e6c696e6573

    (** val complete :
        (unit, io -> out -> string list -> string list -> (string -> string ->
        bool) -> (string list -> string) -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let complete = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6d706c657465

    (** val wrapper : (unit, string) Soma_effect.callback **)

    let wrapper = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77726170706572

    (** val no_input :
        (unit, unit -> string Soma_handles.promise) Soma_effect.callback **)

    let no_input = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e6f5f696e707574

    (** val read_path :
        (unit, io -> string -> (string, string) Stdlib.result
        Soma_handles.promise) Soma_effect.callback **)

    let read_path = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f70617468

    type write_call =
      Soma_callable_09d1621487fd79db17fd539c6a7dcffbac749df4be83010f3678ce22e38b72c3.t

    (** val write_native : (unit, write_call) Soma_effect.callback **)

    let write_native = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77726974655f6e6174697665

    (** val write_path :
        (unit, write_call -> bool option -> io -> string -> string -> unit
        Soma_handles.promise) Soma_effect.callback **)

    let write_path = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_77726974655f70617468

    (** val read_fd :
        (unit, io -> Uint63.t -> Uint63.t -> string Soma_handles.promise)
        Soma_effect.callback **)

    let read_fd = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f6664

    (** val subshell :
        (unit, io -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback
        -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let subshell = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7375627368656c6c

    (** val script_exit :
        (unit, (unit, Uint63.t Soma_handles.promise) Soma_effect.callback ->
        Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let script_exit = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7363726970745f65786974

    (** val launch :
        (unit, io -> string -> (unit -> string Soma_handles.promise) -> (string
        -> (string, string) Stdlib.result Soma_handles.promise) -> (Uint63.t ->
        Uint63.t -> string Soma_handles.promise) -> ((unit, Uint63.t
        Soma_handles.promise) Soma_effect.callback -> Uint63.t
        Soma_handles.promise) -> ((unit, Uint63.t Soma_handles.promise)
        Soma_effect.callback -> Uint63.t Soma_handles.promise) -> (string ->
        ((unit -> string Soma_handles.promise) * out) -> Uint63.t
        Soma_handles.promise) -> (Uint63.t -> Soma_effect.text_buffer) -> (string
        -> char -> Uint63.t option) -> (string -> Uint63.t -> Uint63.t -> string)
        -> (Soma_effect.text_buffer -> string -> unit) ->
        (Soma_effect.text_buffer -> string) -> string -> string list -> (unit ->
        string Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let launch = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c61756e6368

    (** val strings : (unit, utility_strings) Soma_effect.callback **)

    let strings = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737472696e6773

    (** val escape : (unit, string -> string * bool) Soma_effect.callback **)

    let escape = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_657363617065

    (** val echo :
        (unit, utility_strings -> (string -> string * bool) -> (string -> unit
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let echo = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6563686f

    (** val echo_to :
        (unit, (utility_strings -> (string -> string * bool) -> (string -> unit
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) ->
        utility_strings -> (string -> string * bool) -> out -> string list ->
        Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let echo_to = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6563686f5f746f

    (** val printf_format :
        (unit, string -> string list -> string * string list) Soma_effect.callback **)

    let printf_format = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e74665f666f726d6174

    (** val printf :
        (unit, (string -> string list -> string * string list) -> (string ->
        string -> unit) -> (string -> unit Soma_handles.promise) -> (string ->
        unit Soma_handles.promise) -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let printf = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e7466

    (** val printf_to :
        (unit, ((string -> string list -> string * string list) -> (string ->
        string -> unit) -> (string -> unit Soma_handles.promise) -> (string ->
        unit Soma_handles.promise) -> string list -> Uint63.t
        Soma_handles.promise) -> (string -> string list -> string * string list)
        -> (string -> string -> unit) -> out -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let printf_to = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072696e74665f746f

    (** val read_directory :
        (unit, string Soma_handles.reference command shell_state -> string)
        Soma_effect.callback **)

    let read_directory = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_726561645f6469726563746f7279

    (** val pwd :
        (unit, (string Soma_handles.reference command shell_state -> string) ->
        (string -> string -> string) -> string -> io -> out -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let pwd = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_707764

    (** val path_io :
        (unit, (io, node, Bytes.t, out, unit -> string Soma_handles.promise)
        path_io_type) Soma_effect.callback **)

    let path_io = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f696f

    (** val tee :
        (unit, (io, node, Bytes.t, out, unit -> string Soma_handles.promise)
        path_io_type -> io -> out -> string list -> (unit -> string
        Soma_handles.promise) -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let tee = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_746565

    (** val permissions : (unit, node -> string) Soma_effect.callback **)

    let permissions = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7065726d697373696f6e73

    (** val ls_time : (unit, scalar -> string) Soma_effect.callback **)

    let ls_time = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c735f74696d65

    (** val directory_listing :
        (unit, (node -> string) -> (scalar -> string) -> out -> (node, scalar,
        bool Soma_handles.reference) listing) Soma_effect.callback **)

    let directory_listing = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726563746f72795f6c697374696e67

    (** val ls :
        (unit, (node, scalar, bool Soma_handles.reference) listing -> (string ->
        node) -> (Soma_handles.exception_value -> bool) -> string list ->
        Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let ls = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c73

    (** val absolute : (unit, io -> string -> string) Soma_effect.callback **)

    let absolute = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6162736f6c757465

    (** val mutation_effects :
        (unit, (string -> string -> node option) -> (string -> string ->
        node * string) -> (string -> string) -> (Soma_handles.exception_value ->
        bool) -> (Uint63.t -> (string, node) Soma_effect.table) -> ((string,
        node) Soma_effect.table -> Uint63.t -> node) -> (string -> string -> unit
        Soma_handles.promise) -> io -> out -> (node, (string, node)
        Soma_effect.table, scalar) mutation_effects_type) Soma_effect.callback **)

    let mutation_effects = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d75746174696f6e5f65666665637473

    (** val mutate :
        (unit, (node, (string, node) Soma_effect.table, scalar)
        mutation_effects_type -> mutation -> string -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let mutate = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d7574617465

    (** val tools :
        (unit, (unit -> Uint63.t Soma_handles.promise) -> builtin -> (unit ->
        context) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let tools = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_746f6f6c73

    (** val compat : (unit, context compat_strings) Soma_effect.callback **)

    let compat = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6d706174

    (** val grep :
        (unit, context -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let grep = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_67726570

    (** val find :
        (unit, context -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let find = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696e64

    (** val checksum :
        (unit, string -> context -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let checksum = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636865636b73756d

    (** val prefixed :
        (unit, string list -> context compat_strings -> (unit -> context) ->
        string -> (context -> string list -> Uint63.t Soma_handles.promise) ->
        string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let prefixed = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7072656669786564

    (** val ugrep :
        (unit, string list -> context compat_strings -> (unit -> context) ->
        string -> string -> string -> (context -> string list -> Uint63.t
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let ugrep = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7567726570

    (** val bfs :
        (unit, string list -> context compat_strings -> (unit -> context) ->
        string -> string -> string -> (context -> string list -> Uint63.t
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let bfs = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_626673

    (** val checksum_route :
        (unit, string list -> context compat_strings -> (unit -> context) ->
        string -> (string -> context -> string list -> Uint63.t
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let checksum_route = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636865636b73756d5f726f757465

    (** val lines : (unit, line_effects) Soma_effect.callback **)

    let lines = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c696e6573

    (** val line_texts : (unit, unit -> line_literals) Soma_effect.callback **)

    let line_texts = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c696e655f7465787473

    type line_input = Shell_lines.input_effects

    type line_output = Shell_lines.output_effects

    (** val nl :
        (unit, line_input -> line_output -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let nl = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e6c

    (** val nl_route :
        (unit, (line_input -> line_output -> string list -> Uint63.t
        Soma_handles.promise) -> (string -> bool) -> (string -> Uint63.t -> char)
        -> ((string -> bool) -> string list -> string list) -> (unit -> string
        Soma_handles.promise) -> (string -> (string, string) Stdlib.result
        Soma_handles.promise) -> line_effects -> line_literals -> (string -> unit
        Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> string
        list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let nl_route = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6e6c5f726f757465

    (** val copy_node : (unit, node -> node) Soma_effect.callback **)

    let copy_node = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f70795f6e6f6465

    (** val copy :
        (unit, io -> out -> (string -> string) -> (node -> node) -> string ->
        string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let copy = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f7079

    type ('f, 'o) lookup_effects_type = ('f, 'o) Shell_lookup.effects

    (** val lookup_effects :
        (unit, io -> out -> (string -> string option) -> ((string * string
        Soma_handles.reference command) list, out) lookup_effects_type)
        Soma_effect.callback **)

    let lookup_effects = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c6f6f6b75705f65666665637473

    (** val type_command :
        (unit, ((string * string Soma_handles.reference command) list, out)
        lookup_effects_type -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let type_command = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_747970655f636f6d6d616e64

    (** val which :
        (unit, ((string * string Soma_handles.reference command) list, out)
        lookup_effects_type -> string -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let which = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7768696368

    (** val clock_texts : (unit, unit -> texts) Soma_effect.callback **)

    let clock_texts = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636c6f636b5f7465787473

    (** val compatibility_output :
        (unit, (string -> unit Soma_handles.promise) -> texts -> compatibility ->
        string list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let compatibility_output = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_636f6d7061746962696c6974795f6f7574707574

    (** val sleep_effects :
        (unit, scalar sleep_effects_type) Soma_effect.callback **)

    let sleep_effects = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736c6565705f65666665637473

    (** val sleep :
        (unit, scalar sleep_effects_type -> scalar -> (scalar -> time_word) ->
        (time_word -> unit Soma_handles.promise) -> string list -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let sleep = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_736c656570

    (** val timeout :
        (unit, timeout_effects -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let timeout = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d656f7574

    (** val time :
        (unit, (unit -> scalar) -> (string list -> Uint63.t Soma_handles.promise)
        -> scalar time_effects -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let time = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_74696d65

    (** val strip :
        (unit, utility_strings -> string -> string) Soma_effect.callback **)

    let strip = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7374726970

    (** val basename :
        (unit, (utility_strings -> string -> string) -> utility_strings ->
        (string -> unit Soma_handles.promise) -> (string -> unit
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let basename = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_626173656e616d65

    (** val dirname :
        (unit, (utility_strings -> string -> string) -> utility_strings ->
        (string -> unit Soma_handles.promise) -> (string -> unit
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let dirname = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6469726e616d65

    (** val path_to :
        (unit, ((utility_strings -> string -> string) -> utility_strings ->
        (string -> unit Soma_handles.promise) -> (string -> unit
        Soma_handles.promise) -> string list -> Uint63.t Soma_handles.promise) ->
        (utility_strings -> string -> string) -> utility_strings -> out -> string
        list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let path_to = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f746f

    (** val path_core : (unit, io -> core_paths) Soma_effect.callback **)

    let path_core = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_706174685f636f7265

    (** val realpath :
        (unit, io -> out -> core_paths -> Uint63.t -> string -> string list ->
        Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let realpath = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7265616c70617468

    (** val mode_effects : (unit, node modes) Soma_effect.callback **)

    let mode_effects = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6d6f64655f65666665637473

    (** val opt_flags :
        (unit, string list -> char list * string list) Soma_effect.callback **)

    let opt_flags = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6f70745f666c616773

    (** val chmod :
        (unit, io -> out -> node modes -> (string list -> char list * string
        list) -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let chmod = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_63686d6f64

    (** val patch_effects :
        (unit, io -> out -> (unit -> string Soma_handles.promise) -> (node,
        string Soma_effect.vector) patch_effects_type) Soma_effect.callback **)

    let patch_effects = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_70617463685f65666665637473

    (** val patch :
        (unit, (node, string Soma_effect.vector) patch_effects_type -> string
        list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let patch = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7061746368

    (** val strftime : (unit, string -> scalar -> string) Soma_effect.callback **)

    let strftime = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_7374726674696d65

    (** val stat_inspection :
        (unit, (bool -> string -> string -> node) -> (string -> scalar -> string)
        -> (node -> string) -> io -> out -> (node, Soma_effect.text_buffer,
        scalar) stat_effects) Soma_effect.callback **)

    let stat_inspection = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_737461745f696e7370656374696f6e

    (** val stat :
        (unit, (node, Soma_effect.text_buffer, scalar) stat_effects -> string
        list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let stat = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_73746174

    (** val has : (unit, char list -> char -> bool) Soma_effect.callback **)

    let has = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_686173

    (** val link :
        (unit, io -> (string list -> char list * string list) -> (char list ->
        char -> bool) -> (string -> Uint63.t Soma_handles.promise) -> (string
        list -> Uint63.t Soma_handles.promise) -> string -> string list -> string
        list -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let link = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_6c696e6b

    (** val file_inspection :
        (unit, (string -> string -> node) -> io -> out -> node file_effects)
        Soma_effect.callback **)

    let file_inspection = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696c655f696e7370656374696f6e

    (** val file :
        (unit, node file_effects -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let file = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_66696c65

    (** val yes :
        (unit, line_effects -> (string -> unit Soma_handles.promise) ->
        line_literals -> string list -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let yes = Shell_command_dispatch_bindings.soma_native_7368656c6c5f636f6d6d616e645f64697370617463685f7072696d697469766573_796573

    (** val returned : 'a1 -> 'a1 **)

    let returned value =
      value

    (** val body :
        ((io -> string list -> (unit -> string Soma_handles.promise) -> out ->
        Uint63.t Soma_handles.promise) -> (io -> string -> (unit -> string
        Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise) -> io ->
        string list -> (unit -> string Soma_handles.promise) -> out -> Uint63.t
        Soma_handles.promise) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic stdout), (Obj.magic ()))), (fun stdout0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic stderr), (Obj.magic ()))),
        (fun stderr0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic io_state), (Obj.magic ()))), (fun io_state0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic directory),
        (Obj.magic ()))), (fun directory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic length), (Obj.magic ()))),
        (fun length0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic byte), (Obj.magic ()))), (fun byte0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic concat), (Obj.magic ()))),
        (fun concat0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic append), (Obj.magic ()))), (fun append0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic tail), (Obj.magic ()))),
        (fun tail0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic filter), (Obj.magic ()))), (fun filter0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic all), (Obj.magic ()))),
        (fun all0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic drop), (Obj.magic ()))), (fun drop0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic buffer0), (Obj.magic ()))),
        (fun buffer1 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic iter), (Obj.magic ()))), (fun iter0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic add_char), (Obj.magic ()))),
        (fun add_char0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic add_text), (Obj.magic ()))), (fun add_text0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic contents),
        (Obj.magic ()))), (fun contents0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic index), (Obj.magic ()))),
        (fun index0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic substring), (Obj.magic ()))), (fun substring0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic make_node),
        (Obj.magic ()))), (fun make_node0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic make_directory),
        (Obj.magic ()))), (fun make_directory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic remove), (Obj.magic ()))),
        (fun remove0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic touch), (Obj.magic ()))), (fun touch0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic uname), (Obj.magic ()))),
        (fun uname0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic whoami), (Obj.magic ()))), (fun whoami0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic hostname), (Obj.magic ()))),
        (fun hostname0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic nproc), (Obj.magic ()))), (fun nproc0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic identity), (Obj.magic ()))),
        (fun identity0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic zero_float), (Obj.magic ()))), (fun zero_float0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic minute_divide),
        (Obj.magic ()))), (fun minute_divide0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic minute_remainder),
        (Obj.magic ()))), (fun minute_remainder0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic integer), (Obj.magic ()))),
        (fun integer0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic subtract), (Obj.magic ()))), (fun subtract0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic divide),
        (Obj.magic ()))), (fun divide0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic remainder), (Obj.magic ()))),
        (fun remainder0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic render_time), (Obj.magic ()))), (fun render_time0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic wide),
        (Obj.magic ()))), (fun wide0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic sleep_ns), (Obj.magic ()))),
        (fun sleep_ns0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic clock), (Obj.magic ()))), (fun clock0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic read_clock), (Obj.magic ()))),
        (fun read_clock0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic maximum), (Obj.magic ()))), (fun maximum0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic timeout_record),
        (Obj.magic ()))), (fun timeout_record0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic time_record), (Obj.magic ()))),
        (fun time_record0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic resolve_native), (Obj.magic ()))), (fun resolve_native0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic resolve),
        (Obj.magic ()))), (fun resolve0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic lookup_native), (Obj.magic ()))),
        (fun lookup_native0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic lookup), (Obj.magic ()))), (fun lookup0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic parent_native), (Obj.magic ()))),
        (fun parent_native0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic parent), (Obj.magic ()))), (fun parent0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic predicate_native),
        (Obj.magic ()))), (fun predicate_native0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic predicate), (Obj.magic ()))),
        (fun predicate0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic external_native), (Obj.magic ()))), (fun external_native0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic external0),
        (Obj.magic ()))), (fun external1 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic names_value), (Obj.magic ()))),
        (fun names_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic contexts_value), (Obj.magic ()))), (fun contexts_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic enter),
        (Obj.magic ()))), (fun enter0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic context_for), (Obj.magic ()))),
        (fun context_for0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic path_effects), (Obj.magic ()))), (fun path_effects0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic path_lookup),
        (Obj.magic ()))), (fun path_lookup0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic classify), (Obj.magic ()))),
        (fun classify0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic jj), (Obj.magic ()))), (fun jj0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic inbox), (Obj.magic ()))),
        (fun inbox0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic source_command), (Obj.magic ()))), (fun source_command0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic export_command),
        (Obj.magic ()))), (fun export_command0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic set_command), (Obj.magic ()))),
        (fun set_command0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic environment_command), (Obj.magic ()))),
        (fun environment_command0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic printenv_command), (Obj.magic ()))),
        (fun printenv_command0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic directory_command), (Obj.magic ()))),
        (fun directory_command0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic unset), (Obj.magic ()))), (fun unset0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic shift), (Obj.magic ()))),
        (fun shift0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic trap), (Obj.magic ()))), (fun trap0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic exit), (Obj.magic ()))),
        (fun exit0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic flow_return), (Obj.magic ()))), (fun flow_return0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic flow_break),
        (Obj.magic ()))), (fun flow_break0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic flow_continue), (Obj.magic ()))),
        (fun flow_continue0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic consumable), (Obj.magic ()))), (fun consumable0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic set_variable),
        (Obj.magic ()))), (fun set_variable0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic read), (Obj.magic ()))),
        (fun read0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic expr), (Obj.magic ()))), (fun expr0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic arithmetic), (Obj.magic ()))),
        (fun arithmetic0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic checked), (Obj.magic ()))), (fun checked0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic builtins), (Obj.magic ()))),
        (fun builtins0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic shell_builtins), (Obj.magic ()))), (fun shell_builtins0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic starts),
        (Obj.magic ()))), (fun starts0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic unlines), (Obj.magic ()))),
        (fun unlines0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic complete), (Obj.magic ()))), (fun complete0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic wrapper),
        (Obj.magic ()))), (fun wrapper0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic no_input), (Obj.magic ()))),
        (fun no_input0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic read_path), (Obj.magic ()))), (fun read_path0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic write_native),
        (Obj.magic ()))), (fun write_native0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic write_path), (Obj.magic ()))),
        (fun write_path0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic read_fd), (Obj.magic ()))), (fun read_fd0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic subshell), (Obj.magic ()))),
        (fun subshell0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic script_exit), (Obj.magic ()))), (fun script_exit0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic launch),
        (Obj.magic ()))), (fun launch0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic strings), (Obj.magic ()))),
        (fun strings0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic escape), (Obj.magic ()))), (fun escape0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic echo), (Obj.magic ()))),
        (fun echo0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic echo_to), (Obj.magic ()))), (fun echo_to0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic printf_format), (Obj.magic ()))),
        (fun printf_format0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic printf), (Obj.magic ()))), (fun printf0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic printf_to), (Obj.magic ()))),
        (fun printf_to0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic read_directory), (Obj.magic ()))), (fun read_directory0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic pwd),
        (Obj.magic ()))), (fun pwd0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic path_io), (Obj.magic ()))),
        (fun path_io0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic tee), (Obj.magic ()))), (fun tee0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic permissions), (Obj.magic ()))),
        (fun permissions0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic ls_time), (Obj.magic ()))), (fun ls_time0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic directory_listing),
        (Obj.magic ()))), (fun directory_listing0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic ls), (Obj.magic ()))),
        (fun ls0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic absolute), (Obj.magic ()))), (fun absolute0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic mutation_effects), (Obj.magic ()))),
        (fun mutation_effects0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic mutate), (Obj.magic ()))), (fun mutate0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic tools), (Obj.magic ()))),
        (fun tools0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic compat), (Obj.magic ()))), (fun compat0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic grep), (Obj.magic ()))),
        (fun grep0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic find), (Obj.magic ()))), (fun find0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic checksum), (Obj.magic ()))),
        (fun checksum0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic prefixed), (Obj.magic ()))), (fun prefixed0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic ugrep),
        (Obj.magic ()))), (fun ugrep0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic bfs), (Obj.magic ()))),
        (fun bfs0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic checksum_route), (Obj.magic ()))), (fun checksum_route0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic lines),
        (Obj.magic ()))), (fun lines0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic line_texts), (Obj.magic ()))),
        (fun line_texts0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic nl), (Obj.magic ()))), (fun nl0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic nl_route), (Obj.magic ()))),
        (fun nl_route0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic copy_node), (Obj.magic ()))), (fun copy_node0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic copy),
        (Obj.magic ()))), (fun copy0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic lookup_effects),
        (Obj.magic ()))), (fun lookup_effects0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic type_command), (Obj.magic ()))),
        (fun type_command0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic which), (Obj.magic ()))), (fun which0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic clock_texts), (Obj.magic ()))),
        (fun clock_texts0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic compatibility_output), (Obj.magic ()))),
        (fun compatibility_output0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic sleep_effects), (Obj.magic ()))),
        (fun sleep_effects0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic sleep), (Obj.magic ()))), (fun sleep0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic timeout), (Obj.magic ()))),
        (fun timeout0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic time), (Obj.magic ()))), (fun time0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic strip), (Obj.magic ()))),
        (fun strip0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic basename), (Obj.magic ()))), (fun basename0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic dirname),
        (Obj.magic ()))), (fun dirname0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic path_to), (Obj.magic ()))),
        (fun path_to0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic path_core), (Obj.magic ()))), (fun path_core0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic realpath),
        (Obj.magic ()))), (fun realpath0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic mode_effects), (Obj.magic ()))),
        (fun mode_effects0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic opt_flags), (Obj.magic ()))), (fun opt_flags0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic chmod),
        (Obj.magic ()))), (fun chmod0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic patch_effects), (Obj.magic ()))),
        (fun patch_effects0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic patch), (Obj.magic ()))), (fun patch0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic strftime), (Obj.magic ()))),
        (fun strftime0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic stat_inspection), (Obj.magic ()))), (fun stat_inspection0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic stat),
        (Obj.magic ()))), (fun stat0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic has), (Obj.magic ()))),
        (fun has0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic link), (Obj.magic ()))), (fun link0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic file_inspection),
        (Obj.magic ()))), (fun file_inspection0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic file), (Obj.magic ()))),
        (fun file0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic yes), (Obj.magic ()))), (fun yes0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic pure), (Obj.magic ()))),
        (fun pure0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic map), (Obj.magic ()))), (fun map0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic different), (Obj.magic ()))),
        (fun different_node -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic different), (Obj.magic ()))), (fun different_text ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic borrow),
        (Obj.magic ()))), (fun borrow_text -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic borrow), (Obj.magic ()))),
        (fun borrow_table -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic borrow), (Obj.magic ()))), (fun borrow_fault ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic borrow),
        (Obj.magic ()))), (fun borrow_directory -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic borrow), (Obj.magic ()))),
        (fun borrow_unreachable -> Soma_effect.bind ((Soma_effect.new_callback
        (fun _ _ -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic assertion),
        (Obj.magic ("unikernel/lx/shell.ml", ((Uint63.of_int (399)),
          (Uint63.of_int (30))))))),
        (fun error -> Soma_effect.throw (Obj.magic error))))),
        (fun unreachable ->
        let unreachable0 = Obj.magic borrow_unreachable unreachable in
        let timeout_missing0 = Obj.magic borrow_text timeout_missing in
        let string_table0 = Obj.magic borrow_table string_table in
        let is_vfs_error = Obj.magic borrow_fault vfs_fault in
        let directory_kind0 = Obj.magic borrow_directory directory_kind in
        Soma_effect.return (fun command0 run_script io0 argv stdin out0 ->
        let fail = fun rc message ->
          Obj.magic map0 (fun _ -> rc) (Obj.magic stderr0 out0 message)
        in
        let ctx = fun _ ->
          Obj.magic context_for0 contexts_value0 command0 io0 stdin out0
        in
        let path_lookup1 = fun name ->
          Obj.magic path_lookup0 (Obj.magic path_effects0 io0) name
        in
        (match Obj.magic enter0 names_value0 io0 argv with
         | Shell_command_envelope.Empty -> Obj.magic pure0 (Uint63.of_int (0))
         | Shell_command_envelope.Selected (name, args) ->
           let selected =
             Obj.magic classify0 (fun _ ->
               Obj.magic different_node (path_lookup1 "jj") None) name args
           in
           (match selected with
            | Shell_command.Builtin_true -> Obj.magic pure0 (Uint63.of_int (0))
            | Shell_command.Builtin_false -> Obj.magic pure0 (Uint63.of_int (1))
            | Shell_command.Builtin_builtin -> command0 io0 args stdin out0
            | Shell_command.Builtin_git ->
              fail (Uint63.of_int (1)) (Obj.magic jj0 args)
            | Shell_command.Builtin_pantheon_inbox ->
              Obj.magic inbox0 (ctx ()) args
            | Shell_command.Builtin_eval ->
              run_script io0 (Obj.magic concat0 " " args) stdin out0
            | Shell_command.Builtin_source ->
              Obj.magic source_command0 run_script io0 argv stdin out0 name args
            | Shell_command.Builtin_unset -> Obj.magic unset0 io0 args
            | Shell_command.Builtin_export ->
              Obj.magic export_command0 command0 io0 argv stdin out0 name args
            | Shell_command.Builtin_set ->
              Obj.magic set_command0 command0 io0 argv stdin out0 args
            | Shell_command.Builtin_shift -> Obj.magic shift0 io0 args
            | Shell_command.Builtin_exit -> Obj.magic exit0 io0 args
            | Shell_command.Builtin_return -> Obj.magic flow_return0 io0 args
            | Shell_command.Builtin_break -> Obj.magic flow_break0 args
            | Shell_command.Builtin_continue -> Obj.magic flow_continue0 args
            | Shell_command.Builtin_read ->
              Obj.magic read0 io0 consumable0 stdin buffer1 iter0 add_char0
                contents0 (Obj.magic set_variable0 io0) args
            | Shell_command.Builtin_double_test ->
              Obj.magic checked0 out0 (fun dbl args0 ->
                Obj.magic predicate0 predicate_native0 io0 dbl args0) expr0
                concat0 (Obj.magic arithmetic0 io0) selected name args
            | Shell_command.Builtin_arithmetic ->
              Obj.magic checked0 out0 (fun dbl args0 ->
                Obj.magic predicate0 predicate_native0 io0 dbl args0) expr0
                concat0 (Obj.magic arithmetic0 io0) selected name args
            | Shell_command.Builtin_let ->
              Obj.magic checked0 out0 (fun dbl args0 ->
                Obj.magic predicate0 predicate_native0 io0 dbl args0) expr0
                concat0 (Obj.magic arithmetic0 io0) selected name args
            | Shell_command.Builtin_trap -> Obj.magic trap0 io0 args
            | Shell_command.Builtin_compgen ->
              Obj.magic complete0 io0 out0 shell_builtins0 builtins0 starts0
                unlines0 args
            | Shell_command.Builtin_shopt -> Obj.magic pure0 (Uint63.of_int (0))
            | Shell_command.Builtin_sh ->
              Obj.magic launch0 io0 wrapper0 no_input0 (Obj.magic read_path0 io0)
                (Obj.magic read_fd0 io0) (Obj.magic subshell0 io0) script_exit0
                (fun text streams ->
                let (stdin0, out1) = streams in run_script io0 text stdin0 out1)
                buffer1 index0 substring0 add_text0 contents0 name args stdin out0
            | Shell_command.Builtin_echo ->
              Obj.magic echo_to0 echo0 strings0 escape0 out0 args
            | Shell_command.Builtin_printf ->
              Obj.magic printf_to0 printf0 printf_format0
                (Obj.magic set_variable0 io0) out0 args
            | Shell_command.Builtin_pwd ->
              Obj.magic pwd0 read_directory0 append0 "\n" io0 out0
            | Shell_command.Builtin_cd ->
              Obj.magic directory_command0 io0 argv stdin out0 args
            | Shell_command.Builtin_tee ->
              Obj.magic tee0 path_io0 io0 out0 args stdin
            | Shell_command.Builtin_ls ->
              Obj.magic ls0
                (Obj.magic directory_listing0 permissions0 ls_time0 out0)
                (fun path ->
                fst
                  (Obj.magic resolve0 resolve_native0 None None
                    (Obj.magic directory0 (Obj.magic io_state0 io0)) path))
                is_vfs_error args
            | Shell_command.Builtin_mkdir ->
              let effects =
                Obj.magic mutation_effects0 (fun cwd path ->
                  Obj.magic lookup0 lookup_native0 None cwd path)
                  (fun cwd path -> Obj.magic parent0 parent_native0 cwd path)
                  (Obj.magic absolute0 io0) is_vfs_error string_table0
                  (fun table0 mode ->
                  Obj.magic make_node0 (directory_kind0 table0) mode)
                  (fun path data ->
                  Obj.magic write_path0 write_native0 None io0 path data) io0 out0
              in
              let operation =
                match selected with
                | Shell_command.Builtin_mkdir -> make_directory0
                | Shell_command.Builtin_rm -> remove0
                | _ -> touch0
              in
              Obj.magic mutate0 effects operation name args
            | Shell_command.Builtin_rm ->
              let effects =
                Obj.magic mutation_effects0 (fun cwd path ->
                  Obj.magic lookup0 lookup_native0 None cwd path)
                  (fun cwd path -> Obj.magic parent0 parent_native0 cwd path)
                  (Obj.magic absolute0 io0) is_vfs_error string_table0
                  (fun table0 mode ->
                  Obj.magic make_node0 (directory_kind0 table0) mode)
                  (fun path data ->
                  Obj.magic write_path0 write_native0 None io0 path data) io0 out0
              in
              let operation =
                match selected with
                | Shell_command.Builtin_mkdir -> make_directory0
                | Shell_command.Builtin_rm -> remove0
                | _ -> touch0
              in
              Obj.magic mutate0 effects operation name args
            | Shell_command.Builtin_touch ->
              let effects =
                Obj.magic mutation_effects0 (fun cwd path ->
                  Obj.magic lookup0 lookup_native0 None cwd path)
                  (fun cwd path -> Obj.magic parent0 parent_native0 cwd path)
                  (Obj.magic absolute0 io0) is_vfs_error string_table0
                  (fun table0 mode ->
                  Obj.magic make_node0 (directory_kind0 table0) mode)
                  (fun path data ->
                  Obj.magic write_path0 write_native0 None io0 path data) io0 out0
              in
              let operation =
                match selected with
                | Shell_command.Builtin_mkdir -> make_directory0
                | Shell_command.Builtin_rm -> remove0
                | _ -> touch0
              in
              Obj.magic mutate0 effects operation name args
            | Shell_command.Builtin_test ->
              Obj.magic checked0 out0 (fun dbl args0 ->
                Obj.magic predicate0 predicate_native0 io0 dbl args0) expr0
                concat0 (Obj.magic arithmetic0 io0) selected name args
            | Shell_command.Builtin_egrep ->
              Obj.magic prefixed0 argv compat0 ctx "-E" grep0 args
            | Shell_command.Builtin_fgrep ->
              Obj.magic prefixed0 argv compat0 ctx "-F" grep0 args
            | Shell_command.Builtin_ugrep ->
              Obj.magic ugrep0 argv compat0 ctx "--ignore-files" "--hidden"
                "--encoding=" grep0 args
            | Shell_command.Builtin_bfs ->
              Obj.magic bfs0 argv compat0 ctx "-S" "-regextype"
                "findutils-default" find0 args
            | Shell_command.Builtin_md5sum ->
              Obj.magic checksum_route0 argv compat0 ctx name checksum0 args
            | Shell_command.Builtin_nl ->
              Obj.magic nl_route0 nl0 (fun text ->
                Obj.magic different_text text "") byte0 filter0 stdin
                (fun path -> Obj.magic read_path0 io0 path) lines0
                (Obj.magic line_texts0 ()) (fun text ->
                Obj.magic stdout0 out0 text) (fun text ->
                Obj.magic stderr0 out0 text) args
            | Shell_command.Builtin_cp ->
              Obj.magic copy0 io0 out0 (Obj.magic absolute0 io0) copy_node0 name
                args
            | Shell_command.Builtin_type ->
              Obj.magic type_command0
                (Obj.magic lookup_effects0 io0 out0 path_lookup1) args
            | Shell_command.Builtin_command_args -> command0 io0 args stdin out0
            | Shell_command.Builtin_command_path ->
              command0 io0 (Obj.magic tail0 args) stdin out0
            | Shell_command.Builtin_which ->
              Obj.magic which0 (Obj.magic lookup_effects0 io0 out0 path_lookup1)
                name args
            | Shell_command.Builtin_env ->
              Obj.magic environment_command0 command0 io0 argv stdin out0 args
            | Shell_command.Builtin_printenv ->
              Obj.magic printenv_command0 command0 io0 argv stdin out0 args
            | Shell_command.Builtin_uname ->
              let operation =
                match selected with
                | Shell_command.Builtin_uname -> uname0
                | Shell_command.Builtin_whoami -> whoami0
                | Shell_command.Builtin_hostname -> hostname0
                | Shell_command.Builtin_nproc -> nproc0
                | _ -> identity0
              in
              Obj.magic compatibility_output0 (fun text ->
                Obj.magic stdout0 out0 text) (Obj.magic clock_texts0 ())
                operation args
            | Shell_command.Builtin_whoami ->
              let operation =
                match selected with
                | Shell_command.Builtin_uname -> uname0
                | Shell_command.Builtin_whoami -> whoami0
                | Shell_command.Builtin_hostname -> hostname0
                | Shell_command.Builtin_nproc -> nproc0
                | _ -> identity0
              in
              Obj.magic compatibility_output0 (fun text ->
                Obj.magic stdout0 out0 text) (Obj.magic clock_texts0 ())
                operation args
            | Shell_command.Builtin_hostname ->
              let operation =
                match selected with
                | Shell_command.Builtin_uname -> uname0
                | Shell_command.Builtin_whoami -> whoami0
                | Shell_command.Builtin_hostname -> hostname0
                | Shell_command.Builtin_nproc -> nproc0
                | _ -> identity0
              in
              Obj.magic compatibility_output0 (fun text ->
                Obj.magic stdout0 out0 text) (Obj.magic clock_texts0 ())
                operation args
            | Shell_command.Builtin_nproc ->
              let operation =
                match selected with
                | Shell_command.Builtin_uname -> uname0
                | Shell_command.Builtin_whoami -> whoami0
                | Shell_command.Builtin_hostname -> hostname0
                | Shell_command.Builtin_nproc -> nproc0
                | _ -> identity0
              in
              Obj.magic compatibility_output0 (fun text ->
                Obj.magic stdout0 out0 text) (Obj.magic clock_texts0 ())
                operation args
            | Shell_command.Builtin_id ->
              let operation =
                match selected with
                | Shell_command.Builtin_uname -> uname0
                | Shell_command.Builtin_whoami -> whoami0
                | Shell_command.Builtin_hostname -> hostname0
                | Shell_command.Builtin_nproc -> nproc0
                | _ -> identity0
              in
              Obj.magic compatibility_output0 (fun text ->
                Obj.magic stdout0 out0 text) (Obj.magic clock_texts0 ())
                operation args
            | Shell_command.Builtin_sleep ->
              Obj.magic sleep0 sleep_effects0 zero_float0 wide0 sleep_ns0 args
            | Shell_command.Builtin_timeout ->
              Obj.magic timeout0
                (Obj.magic timeout_record0 length0 drop0 all0 (fun cmd ->
                  command0 io0 cmd stdin out0) (fun _ ->
                  fail (Uint63.of_int (125))
                    (timeout_missing0 (Obj.magic clock_texts0 ()))))
                args
            | Shell_command.Builtin_time ->
              Obj.magic time0 (fun _ -> Obj.magic read_clock0 clock0 ())
                (fun cmd -> command0 io0 cmd stdin out0)
                (Obj.magic time_record0 (fun _ ->
                  Obj.magic read_clock0 clock0 ()) (fun now start ->
                  Obj.magic subtract0 now start) (fun dt ->
                  Obj.magic render_time0
                    (Obj.magic integer0 (Obj.magic divide0 dt minute_divide0))
                    (Obj.magic remainder0 dt minute_remainder0))
                  (fun text -> Obj.magic stderr0 out0 text))
                args
            | Shell_command.Builtin_expr ->
              Obj.magic checked0 out0 (fun dbl args0 ->
                Obj.magic predicate0 predicate_native0 io0 dbl args0) expr0
                concat0 (Obj.magic arithmetic0 io0) selected name args
            | Shell_command.Builtin_basename ->
              Obj.magic path_to0 basename0 strip0 strings0 out0 args
            | Shell_command.Builtin_dirname ->
              Obj.magic path_to0 dirname0 strip0 strings0 out0 args
            | Shell_command.Builtin_realpath ->
              Obj.magic realpath0 io0 out0 (Obj.magic path_core0 io0) maximum0
                name args
            | Shell_command.Builtin_chmod ->
              Obj.magic chmod0 io0 out0 mode_effects0 opt_flags0 args
            | Shell_command.Builtin_apply_patch ->
              Obj.magic patch0 (Obj.magic patch_effects0 io0 out0 stdin) args
            | Shell_command.Builtin_stat ->
              Obj.magic stat0
                (Obj.magic stat_inspection0 (fun follow cwd path ->
                  fst
                    (Obj.magic resolve0 resolve_native0 (Some follow) None cwd
                      path))
                  strftime0 permissions0 io0 out0)
                args
            | Shell_command.Builtin_ln ->
              Obj.magic link0 io0 opt_flags0 has0 (fun message ->
                fail (Uint63.of_int (1)) message) (fun argv0 ->
                command0 io0 argv0 stdin out0) "ln" ("." :: []) args
            | Shell_command.Builtin_file ->
              Obj.magic file0
                (Obj.magic file_inspection0 (fun cwd path ->
                  fst (Obj.magic resolve0 resolve_native0 None None cwd path))
                  io0 out0)
                args
            | Shell_command.Builtin_yes ->
              returned
                (Obj.magic yes0 lines0 (fun text -> Obj.magic stdout0 out0 text)
                  (Obj.magic line_texts0 ()) args)
            | Shell_command.Builtin_external ->
              Obj.magic external1 external_native0 io0 argv stdin out0
            | _ -> Obj.magic tools0 unreachable0 selected ctx args))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((io -> string list -> (unit -> string Soma_handles.promise) ->
        out -> Uint63.t Soma_handles.promise) -> (io -> string -> (unit -> string
        Soma_handles.promise) -> out -> Uint63.t Soma_handles.promise) -> io ->
        string list -> (unit -> string Soma_handles.promise) -> out -> Uint63.t
        Soma_handles.promise) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED SHELL COMMAND DISPATCH *)

(* ---------- the interpreter ---------- *)

let run_parsed command run_script io script ~stdin out =
  let condition = Shell_script.condition State.with_cond io in
  let rec expand_marked ?(split = true) w =
    Shell_script_fields.marked_word io "IFS" " \t\n"
      (fun split ifs word -> Shell_fields_native.marked var_value
        (fun payload ->
          Shell_script_substitution.capture io out Buffer.create Buffer.add_string Buffer.contents Cmd.no_input
            (fun src stdin out -> run_script io src stdin out) (subshell io)
            State.with_subst_status State.with_status payload)
        (fun payload ->
          Shell_script_substitution.arithmetic out " " "sh: " ": " "\n" encode String.concat
            String.trim string_of_int (fun glob split word -> expand ~glob ~split word) (arith_io io) payload)
        (fun () -> Shell_script_fields.live_context io) split ifs word)
      split w
  and expand ?(glob = true) ?(split = true) ?(pattern = false) w =
    Shell_script_fields.expand_word io "IFS" " \t\n" Shell_fields.expand_fields
      Shell_fields_native.fields glob_paths (fun split word -> expand_marked ~split word) glob split pattern w
  and expand_all ?glob ws = Shell_script_fields.expand_all expand glob ws
  and word s = Shell_script_fields.operand " " "" encode String.concat expand Shell_interpreter.Operand_word s
  and pattern s = Shell_script_fields.operand " " "" encode String.concat expand Shell_interpreter.Operand_pattern s
  and var_value spec =
    let invoke = parameter_value ~get:(io_get io) ~set:(set_var io) ~word ~pattern ~arith:(arith_io io) ~report_error:out.e in
    Shell_script_fields.parameter io (fun nounset positions spec -> invoke ~nounset ~pos:positions spec) spec
  and with_redirs ?(persist = false) ?line_delim items ~stdin out k =
    Shell_script_redirection.redirect Shell_script_redirection.providers io expand (channel io) (set_channel io) closed_channel
      (read_fd io) (write_fd io) (read_path io) (fun append path text -> write_path ~append io path text)
      Buffer.create Buffer.add_string Buffer.contents String.contains encode_heredoc
      persist line_delim items stdin out (fun stdin out -> k ~stdin out)
  (* a here-document body with an unquoted delimiter: $ ` and \ are special *)
  and encode_heredoc body = Shell_heredoc.encode scan_dollar body
  and exec_simple run_cmd items (stdin,out) =
    Shell_script_simple.run Shell_script_simple.providers io State.with_subst_status expand
      (fun split word -> expand_marked ~split word) to_pattern display
      (io_get io) (set_var io) (unset_var io)
      (fun ~persist ~delimiter items (stdin,out) body ->
        with_redirs ~persist ?line_delim:delimiter items ~stdin out (fun ~stdin out -> body (stdin,out)))
      (assign_builtin io) builtins (fun argv (stdin,out) -> command io argv stdin out)
      (fun body (stdin,out) -> run_cmd body stdin out) (test_eval io ~dbl:true) stdin out items
  in
  Shell_script_runners.run_scoped Shell_script.run_list
    (Shell_script.run_command Shell_script.providers) io condition subshell consumable Shell_script.view_command
    exec_simple (fun rd (stdin,out) k -> with_redirs rd ~stdin out (fun ~stdin out -> k (stdin,out)))
    expand expand_all (set_var io) State.with_status Buffer.create Buffer.add_string Buffer.contents stdin out script

let script_body command run_script io (src : string) stdin out : int Lwt.t =
  Shell_interpreter.script_complete lex parse_tokens "sh: parser recursion budget exhausted\n" src
    (fun prepared ->
      Shell_script_entry.run Shell_interpreter.script_dispatch Lwt.map
        (fun script -> run_parsed command run_script io script ~stdin out) (fun () -> assert false) out prepared)

let command, run_script = Shell_mutual_entry.bind_entries command_body script_body

let run io argv=Shell_runtime.run_with runtime_top_native script_exit
 (fun io argv stdin out->command io argv ~stdin out)io "PWD" "PWD" argv
