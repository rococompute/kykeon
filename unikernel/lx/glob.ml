(* Shell/file-tool pattern policy is defined and checked in Soma. *)
module Policy = Shell_glob
let class_pred = Policy.class_pred
let lower = Policy.lower
let bracket pattern index =
  if index < 0 then invalid_arg "glob bracket index";
  if index >= String.length pattern then None else Policy.bracket pattern index
let matches ?(slash = false) ?(icase = false) pattern text = Policy.matches slash icase pattern text
let is_pattern = Policy.is_pattern
let strip_prefix ~longest pattern text = Policy.strip_prefix longest pattern text
let strip_suffix ~longest pattern text = Policy.strip_suffix longest pattern text
