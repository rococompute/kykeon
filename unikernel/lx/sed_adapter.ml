(* Native regex/group/string primitives, mutable storage and unbounded
   stepping. sed parsing/substitution/execution decisions are generated Soma. *)
module P = Sed_policy
let group_text groups number = try Re.Group.get groups number with _ -> ""
let intrinsics : (Regex.t, Re.Group.t) P.substitution_intrinsics = {
  P.regex_exec = (fun position regex text -> Regex.exec ~pos:position regex text);
  group_offset = (fun groups -> Re.Group.offset groups 0);
  group_text;
  native_length = String.length;
  native_substring = String.sub;
  native_character = (fun text position -> String.make 1 text.[position]);
}
let expand_repl parts groups = P.expand_replacement (group_text groups) parts
let substitute_with native regex parts ~global ~nth text =
  let rec run state = match P.substitution_step native regex parts global nth text state with
    | P.Substitute_more state -> run state
    | P.Substitute_done (text, replaced) -> text, replaced
  in run (P.substitution_start ())
let substitute = substitute_with intrinsics
let selected_with matches ~a1 ~a2 ~neg ~line ~last ~last_re ~state ~store ~fail text =
  let rec run = function
    | P.Selection_done (selected, state, regex) -> store state; last_re := regex; selected
    | P.Selection_error message -> fail message
    | P.Selection_store (state, next) -> store state; run next
    | P.Selection_match (regex, next) ->
        last_re := Some regex;
        let matched = matches regex text in
        run (next matched)
  in run (P.select_instruction a1 a2 neg line last state !last_re)

(* Mutable references and buffers are the runtime storage boundary. *)
type action_result = Outcome of P.execution_outcome | Jump of string
let execute_action_with substitute ~ps ~hs ~tflag ~quit ~status ~write_out ~write_raw ~wfile
    ~append ~flush ~last_line ~read_next ~use_re ~line_number ~filename action =
  let rec run = function
    | P.Execution_done outcome -> Outcome outcome
    | P.Execution_get (field, next) -> run (next !(match field with P.Pattern_space -> ps | P.Hold_space -> hs))
    | P.Execution_put (field, text, next) -> (match field with P.Pattern_space -> ps | P.Hold_space -> hs) := text; run next
    | P.Execution_print (text, next) -> write_out text; run next
    | P.Execution_raw (text, next) -> write_raw text; run next
    | P.Execution_write (file, text, next) -> wfile file text; run next
    | P.Execution_queue (file, text, next) -> append file text; run next
    | P.Execution_flush next -> flush (); run next
    | P.Execution_last next -> run (next (last_line ()))
    | P.Execution_read_next next -> ignore (read_next ()); run next
    | P.Execution_flag next -> run (next !tflag)
    | P.Execution_set_flag (flag, next) -> tflag := flag; run next
    | P.Execution_quit (code, next) -> Option.iter (fun code -> status := code) code; quit := true; run next
    | P.Execution_jump label -> Jump label
    | P.Execution_regex (regex, next) -> run (next (use_re regex))
    | P.Execution_substitute (regex, parts, global, nth, text, next) ->
        let text, did = substitute regex parts ~global ~nth text in run (next text did)
    | P.Execution_translate (source, target, text, next) ->
        let result = String.map (fun c -> match P.translation_index source c with Some k -> target.[k] | None -> c) text in
        run (next result)
    | P.Execution_line_number next -> run (next (line_number ()))
    | P.Execution_format_number (number, next) -> run (next (string_of_int number))
    | P.Execution_filename next -> run (next filename)
  in run action

let scan ~position ~step ~start ~fail =
  let rec run state = match step state with
    | P.Parse_more state -> run state
    | P.Parse_done (next, value) -> position := next; value
    | P.Parse_failed (next, message) -> position := next; fail message
  in run (start !position)
let delimited ~ere ~regex delimiter script ~position ~fail =
  scan ~position ~step:(P.delimiter_step ere regex delimiter script) ~start:P.delimiter_start ~fail
let replacement delimiter script ~position ~fail =
  scan ~position ~step:(P.replacement_parse_step delimiter script) ~start:P.replacement_start ~fail
let text_argument script ~position ~fail =
  scan ~position ~step:(P.text_parse_step script) ~start:P.text_start ~fail

let flatten ~body ~instruction ~opening ~closing program =
  let rec run = function
    | P.Flatten_done operations ->
        Array.map (function P.Flat_instruction ins -> instruction ins
          | P.Flat_open (ins, target) -> opening ins target | P.Flat_close -> closing)
          (Array.of_list operations)
    | P.Flatten_more state -> run (P.flatten_step state)
    | P.Flatten_inspect (ins, next) -> run (next (body ins))
    | P.Flatten_target next -> run (next (ref 0))
    | P.Flatten_set (target, position, next) -> target := position; run next
  in run (P.flatten_step (P.flatten_start program))

let parser_intrinsics : Regex.t P.parser_intrinsics = {
  P.parse_native_integer = int_of_string;
  parse_native_regex = (fun ere icase source ->
    match Regex.compile ~icase (if ere then Regex.Ere else Regex.Bre) source with
    | Ok regex -> P.Compiled regex | Error message -> P.Compile_failed message);
  parse_native_unescape = Stubs.unescape;
  parse_native_trim = String.trim;
}
let parse_with native ~ere script ~fail =
  let rec lexical mode position = match P.lexical_step mode script position with
    | Some next -> lexical mode next | None -> position in
  let rec run = function
    | P.Program_done instructions -> instructions
    | P.Program_more state -> run (P.program_step native ere script state)
    | P.Program_failed (position, message) -> fail position message; assert false
    | P.Program_scan (mode, position, next) -> run (next (lexical mode position))
    | P.Program_delimiter (regex, delimiter, start, next) ->
        let position = ref start in
        let text = delimited ~ere ~regex delimiter script ~position ~fail:(fun message -> fail !position message; assert false) in
        run (next text !position)
    | P.Program_replacement (delimiter, start, next) ->
        let position = ref start in
        let pieces = replacement delimiter script ~position ~fail:(fun message -> fail !position message; assert false) in
        run (next pieces !position)
    | P.Program_text (start, next) ->
        let position = ref start in
        let text = text_argument script ~position ~fail:(fun message -> fail !position message; assert false) in
        run (next text !position)
    | P.Program_flags (flags, next) -> run (P.flags_step native script flags next)
  in run (P.program_step native ere script (P.program_start ()))
