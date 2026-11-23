(* Opaque storage and individual runtime primitives. All execution control,
   including flattening and regex substitution iteration, lives in Source. *)
open Lwt.Infix
module R = Sed_runtime
module P = Sed_policy
let address = function
  | P.Line n -> R.Line n | P.Last -> R.Last | P.Re re -> R.Re re
  | P.Step (n, step) -> R.Step (n, step) | P.Zero -> R.Zero
let second_address = function P.A a -> R.A (address a) | P.Plus n -> R.Plus n | P.Mult n -> R.Mult n
let piece = function P.Lit s -> R.Lit s | P.Group n -> R.Group n | P.Case c -> R.Case c
let pieces xs = List.rev (List.rev_map piece xs)
type cell = Regex.t R.runtime_value ref
type 'i code = ('i, cell) R.flattened_operation array
type table = Writes of (string, Buffer.t) Hashtbl.t | Commands of (int, Regex.t R.execution_command) Hashtbl.t
let writes = function Writes t -> t | _ -> assert false
let commands = function Commands t -> t | _ -> assert false
type 'i bindings = {
  body : 'i -> 'i list option;
  readfile : 'i -> string option;
  make : Regex.t R.instruction_header -> (Regex.t, 'i) R.native_content -> 'i;
  label : 'i -> string option;
  meta : 'i -> Regex.t R.instruction_meta;
  flags : 'i -> R.instruction_flags;
  command : 'i -> Regex.t R.execution_command;
  active : 'i -> bool -> unit;
  ending : 'i -> int -> unit;
  supplied : 'i -> Regex.t -> global:bool -> nth:int -> string -> string * bool;
}
let intrinsics : (Regex.t, Re.Group.t) R.substitution_intrinsics = {
  R.regex_exec = (fun position regex text -> Regex.exec ~pos:position regex text);
  group_offset = (fun groups -> Re.Group.offset groups 0);
  group_text = (fun groups number -> try Re.Group.get groups number with _ -> "");
  native_length = String.length; native_substring = String.sub;
  native_character = (fun text position -> String.make 1 text.[position]);
}
let parser_from (native : Regex.t P.parser_intrinsics) : Regex.t R.parser_intrinsics = {
  R.parse_native_integer = native.P.parse_native_integer;
  parse_native_regex = (fun ere icase source -> match native.parse_native_regex ere icase source with
    | P.Compiled regex -> R.Compiled regex | P.Compile_failed message -> R.Compile_failed message);
  parse_native_unescape = native.parse_native_unescape; parse_native_trim = native.parse_native_trim;
}
let parser_intrinsics = parser_from Sed_adapter.parser_intrinsics
let run ?(parser=parser_intrinsics) bindings ~regex_matches ~read_file ~fail action =
  let rec step = function
  | R.Runtime_done value -> value
  | R.Runtime_failed message -> fail message
  | R.Runtime_impossible -> assert false
  | R.Runtime_again work -> step (R.runtime_step intrinsics parser work)
  | R.Runtime_alloc_ref (value, next) -> step (next (ref value))
  | R.Runtime_get_ref (cell, next) -> step (next !cell)
  | R.Runtime_set_ref (cell, value, next) -> cell := value; step (next ())
  | R.Runtime_alloc_buffer (size, next) -> step (next (Buffer.create size))
  | R.Runtime_buffer_text (buffer, text, next) -> Buffer.add_string buffer text; step (next ())
  | R.Runtime_buffer_char (buffer, character, next) -> Buffer.add_char buffer character; step (next ())
  | R.Runtime_buffer_contents (buffer, next) -> step (next (Buffer.contents buffer))
  | R.Runtime_alloc_writes (size, next) -> step (next (Writes (Hashtbl.create size)))
  | R.Runtime_alloc_commands (size, next) -> step (next (Commands (Hashtbl.create size)))
  | R.Runtime_write_member (table, file, next) -> step (next (Hashtbl.mem (writes table) file))
  | R.Runtime_write_set (table, file, buffer, next) -> Hashtbl.replace (writes table) file buffer; step (next ())
  | R.Runtime_write_find (table, file, next) -> step (next (Hashtbl.find (writes table) file))
  | R.Runtime_command_find (table, pc, next) -> step (next (Hashtbl.find_opt (commands table) pc))
  | R.Runtime_command_set (table, pc, command, next) -> Hashtbl.replace (commands table) pc command; step (next ())
  | R.Runtime_alloc_code (operations, next) -> step (next (Array.of_list operations))
  | R.Runtime_code_snapshot (code, next) -> step (next (Array.to_list code))
  | R.Runtime_code_length (code, next) -> step (next (Array.length code))
  | R.Runtime_code_get (code, pc, next) -> step (next code.(pc))
  | R.Runtime_lines_length (lines, next) -> step (next (Array.length lines))
  | R.Runtime_line_get (lines, index, next) -> step (next lines.(index))
  | R.Runtime_instruction_body (instruction, next) -> step (next (bindings.body instruction))
  | R.Runtime_instruction_readfile (instruction, next) -> step (next (bindings.readfile instruction))
  | R.Runtime_instruction_label (instruction, next) -> step (next (bindings.label instruction))
  | R.Runtime_instruction_meta (instruction, next) -> step (next (bindings.meta instruction))
  | R.Runtime_instruction_flags (instruction, next) -> step (next (bindings.flags instruction))
  | R.Runtime_instruction_command (instruction, next) -> step (next (bindings.command instruction))
  | R.Runtime_instruction_active (instruction, active, next) -> bindings.active instruction active; step (next ())
  | R.Runtime_instruction_end (instruction, ending, next) -> bindings.ending instruction ending; step (next ())
  | R.Runtime_regex_matches (regex, text, next) -> step (next (regex_matches regex text))
  | R.Runtime_read_file (file, next) -> step (next (read_file file))
  | R.Runtime_supplied_substitute (instruction, regex, global, nth, text, next) ->
      let text, did = bindings.supplied instruction regex ~global ~nth text in step (next text did)
  | R.Runtime_translate (source, target, text, next) ->
      let text = String.map (fun c -> match R.translation_index source c with Some k -> target.[k] | None -> c) text in step (next text)
  | R.Runtime_format_word (number, next) -> step (next (string_of_int number))
  | R.Runtime_format_nat (number, next) -> step (next (string_of_int number))
  | R.Runtime_make_instruction (header, content, next) -> step (next (bindings.make header content))
  | R.Runtime_alloc_lines (lines, next) -> step (next (Array.of_list lines))
  | R.Runtime_basename (path, next) -> step (next (Filename.basename path))
  | R.Runtime_dirname (path, next) -> step (next (Filename.dirname path))
  | R.Runtime_concat_path (directory, file, next) -> step (next (Filename.concat directory file))
  in step action

let native_address = function
  | R.Line n -> P.Line n | R.Last -> P.Last | R.Re regex -> P.Re regex
  | R.Step (n, step) -> P.Step (n, step) | R.Zero -> P.Zero
let native_second_address = function R.A a -> P.A (native_address a) | R.Plus n -> P.Plus n | R.Mult n -> P.Mult n
let native_piece = function R.Lit s -> P.Lit s | R.Group n -> P.Group n | R.Case c -> P.Case c
let native_pieces xs = List.rev (List.rev_map native_piece xs)
let option_spec = List.rev (List.rev_map (fun (names, requirement) -> names, match requirement with
  | R.Option_none -> Cmd.No | R.Option_required -> Cmd.Req | R.Option_optional -> Cmd.Opt) R.option_spec)
type command_operations = {
  getopt : string list -> R.option_result;
  read : string -> (string, string) result Lwt.t;
  write : string -> string -> (unit, string) result Lwt.t;
  out : string -> unit Lwt.t;
  error : string -> unit Lwt.t;
}
let operations ctx = {
  getopt = (fun args -> match Cmd.getopt option_spec args with Ok (opts, operands) -> R.Options_ok (opts, operands) | Error message -> R.Options_error message);
  read = Cmd.read_path ctx; write = Cmd.write_path ctx; out = ctx.Cmd.out; error = ctx.err;
}
let path_value = function Ok text -> R.Command_path (R.Path_ok text) | Error message -> R.Command_path (R.Path_error message)
let run_command bindings ~fail ~classify_error ops action =
  let core action = run bindings ~regex_matches:Regex.matches ~read_file:(fun _ -> assert false) ~fail action in
  let emit error text = (if error then ops.error else ops.out) text in
  let rec loop = function
  | R.Command_return value -> Lwt.return value
  | R.Command_again work -> loop (R.command_step work)
  | R.Command_getopt (args, next) -> loop (next (ops.getopt args))
  | R.Command_sync (action, next) -> loop (next (core action))
  | R.Command_try (action, next) ->
      let value = try core action with e -> match classify_error e with
        | Some message -> R.Command_error message | None -> raise e in
      loop (next value)
  | R.Command_apply action -> Lwt.apply (fun () -> loop (action ())) ()
  (* Fuse primitive ABI wrapping into its declared callback. Policy remains
     inside exactly the Source-selected bind or map callback. *)
  | R.Command_bind (R.Command_read path, next) -> ops.read path >>= fun result -> loop (next (path_value result))
  | R.Command_map (R.Command_read path, next) -> ops.read path >|= fun result -> core (next (path_value result))
  | R.Command_bind (R.Command_emit (error, text), next) -> emit error text >>= fun () -> loop (next R.Command_unit)
  | R.Command_map (R.Command_emit (error, text), next) -> emit error text >|= fun () -> core (next R.Command_unit)
  | R.Command_map (R.Command_write (path, text), next) -> ops.write path text >|= fun _ -> core (next R.Command_unit)
  | R.Command_bind (action, next) -> loop action >>= fun value -> loop (next value)
  | R.Command_map (action, next) -> loop action >|= fun value -> core (next value)
  | R.Command_read path -> ops.read path >|= path_value
  | R.Command_write (path, text) -> ops.write path text >|= fun _ -> R.Command_unit
  | R.Command_emit (error, text) -> emit error text >|= fun () -> R.Command_unit
  in
  loop action >|= function R.Command_status status -> status | _ -> assert false
