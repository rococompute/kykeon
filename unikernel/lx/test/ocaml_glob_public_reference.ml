(* Shell/file-tool pattern policy is defined and checked in Soma. *)
module Policy = Shell_glob
let class_pred = Policy.class_pred
let lower = Policy.lower
let bracket = Glob_api.bracket_with invalid_arg String.length Policy.bracket
let matches ?(slash = false) ?(icase = false) pattern text = Policy.matches slash icase pattern text
let is_pattern = Policy.is_pattern
let strip_prefix ~longest pattern text = Policy.strip_prefix longest pattern text
let strip_suffix ~longest pattern text = Policy.strip_suffix longest pattern text
