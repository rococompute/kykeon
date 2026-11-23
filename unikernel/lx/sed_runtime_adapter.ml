(* Opaque storage and individual runtime primitives. All execution control,
   including flattening and regex substitution iteration, lives in Source. *)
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
let run bindings ~regex_matches ~read_file ~fail action =
  let rec step = function
  | R.Runtime_done value -> value
  | R.Runtime_failed message -> fail message
  | R.Runtime_impossible -> assert false
  | R.Runtime_again work -> step (R.runtime_step intrinsics work)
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
  in step action
