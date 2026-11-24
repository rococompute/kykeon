(* Existing canonical regex/group/string/parser primitives only. Execution,
   substitution loops and flattening are generated Soma. *)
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
let parser_intrinsics : Regex.t P.parser_intrinsics = {
  P.parse_native_integer = int_of_string;
  parse_native_regex = (fun ere icase source ->
    match Regex.compile ~icase (if ere then Regex.Ere else Regex.Bre) source with
    | Ok regex -> P.Compiled regex | Error message -> P.Compile_failed message);
  parse_native_unescape = Stubs.unescape;
  parse_native_trim = String.trim;
}
