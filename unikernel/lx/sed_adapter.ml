(* Native regex/group/string primitives and unbounded iteration. sed-specific
   replacement and range decisions are generated from Soma. *)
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
let selected ~a1 ~a2 ~neg ~line ~last ~last_re ~state ~store ~fail text =
  let rec run = function
    | P.Selection_done (selected, state, regex) -> store state; last_re := regex; selected
    | P.Selection_error message -> fail message
    | P.Selection_store (state, next) -> store state; run next
    | P.Selection_match (regex, next) ->
        last_re := Some regex;
        let matched = Regex.matches regex text in
        run (next matched)
  in run (P.select_instruction a1 a2 neg line last state !last_re)
