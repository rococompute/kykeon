(* Frozen guard from 3da02e3, with only String.length and checked parser
   primitives wrapped for observable order/faults and returned-handle identity. *)
exception Fault of string
let events=ref[]
let serial=ref 0
let fault=ref None
let expected=ref ""
let fake=ref false
let size=ref 0
let preset:(char->bool)*int=(fun c->c='z'),17
let returned=Some preset
let emit name pattern index=events:=(name,index,pattern== !expected):: !events;let at= !serial in incr serial;
 if !fault=Some at then raise(Fault name)
module String=struct include String
 let length pattern=emit "length"pattern 0;if !fake then !size else String.length pattern
end
module Shell_glob=struct include Shell_glob
 let bracket pattern index=emit "parse"pattern index;if !fake then returned else Shell_glob.bracket pattern index
end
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
