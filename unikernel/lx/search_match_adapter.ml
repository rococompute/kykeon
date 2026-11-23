(* Regex AST/engine/capture and strict native string primitives. The policies
   and each unbounded iteration step are generated from Soma. *)
module P = Search_match
let policy_syntax = function Regex.Bre -> P.Syntax_bre | Regex.Ere -> P.Syntax_ere | Regex.Rust -> P.Syntax_rust
let native_syntax = function P.Syntax_bre -> Regex.Bre | P.Syntax_ere -> Regex.Ere | P.Syntax_rust -> Regex.Rust
let intrinsics : (Re.t, Re.re, Re.Group.t) P.match_intrinsics = {
  P.native_pattern = (fun syntax source -> match Regex.to_re (native_syntax syntax) source with Ok (pattern, _) -> P.Regex_ok pattern | Error message -> P.Regex_error message);
  native_literal = Re.str;
  native_alternative = Re.alt;
  native_whole_line = (fun pattern -> Re.seq [Re.bos;pattern;Re.eos]);
  native_no_case = Re.no_case;
  native_longest = Re.longest;
  native_compile = Re.compile;
  native_exec = (fun position regex text -> Re.exec_opt ~pos:position regex text);
  native_test = (fun regex text -> Re.execp regex text);
  native_offsets = (fun groups -> Re.Group.offset groups 0);
  native_group = (fun groups number -> try Re.Group.get groups number with _ -> "");
  native_integer = int_of_string_opt;
  native_length = String.length;
  native_substring = String.sub;
  native_byte = String.get;
  native_find = String.index_from_opt;
}
type matcher = { test : string -> bool; groups : string -> Re.Group.t list }
let word_ok text (start, ending) = P.word_ok intrinsics text start ending
let all native regex word text =
  let rec run state = match P.match_step native regex word text state with
    | P.Matches_more state -> run state | P.Matches_done groups -> groups
  in run (P.match_start ())
let build_with native ~syntax ~fixed ~icase ~word ~line ~smart patterns =
  match P.build native (policy_syntax syntax) fixed icase word line smart patterns with
  | P.Regex_error message -> Error message
  | P.Regex_ok (regex, word) ->
      let groups text = all native regex word text in
      let test text = P.test_match native groups regex word text in
      Ok {test;groups}
let expand_with native template group =
  let rec run state = match P.replacement_step native template group state with
    | P.Replacement_more state -> run state | P.Replacement_done text -> text
  in run (P.replacement_start ())
let spans m text = P.spans intrinsics (m.groups text)
let replace_with native m template text =
  let groups = m.groups text in
  P.replace_line native (expand_with native template) groups text
let build ~syntax:kind ~fixed ~icase ~word ~line ~smart patterns = build_with intrinsics ~syntax:kind ~fixed ~icase ~word ~line ~smart patterns
let expand_replacement = expand_with intrinsics
let replace_line = replace_with intrinsics
