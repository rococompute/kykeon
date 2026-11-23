(* Original hunk preparation body with generic API tracing only. *)
exception Primitive_fault of string
let events=ref []
let serial=ref 0
let fault=ref None
let reset ?at ()=events:=[];serial:=0;fault:=at
let emit name args=events:=(name,args)::!events;let i= !serial in incr serial;if !fault=Some i then raise(Primitive_fault name)
module Array=struct include Array
 let of_list values=emit "array"values;Array.of_list values
 let mapi f values=emit "map"(Array.to_list values);Array.mapi f values
 let length values=let count=Array.length values in emit "size"[string_of_int count];count
end
module String=struct include String
 let index_opt text c=emit "index"[text;"0";String.make 1 c];String.index_opt text c
 let index_from_opt text start c=emit "index"[text;string_of_int start;String.make 1 c];String.index_from_opt text start c
 let length text=emit "length"[text];String.length text
 let sub text start count=emit "sub"[text;string_of_int start;string_of_int count];String.sub text start count
end
module Textutil=struct include Textutil
 let split_keep_last delimiter text=emit "split"[String.make 1 delimiter;text];Textutil.split_keep_last delimiter text
 let myers a b=emit "myers"(Array.to_list a@["--"]@Array.to_list b);Textutil.myers a b
 let blocks edits=emit "blocks"[];Textutil.blocks edits
 let format_unified ~context a b blocks=emit "format"[string_of_int context];Textutil.format_unified ~context a b blocks
end
let hunks old_s new_s =
  let mk s = let ls, final = Textutil.split_keep_last '\n' s in
    { Textutil.label = ""; lines = Array.of_list ls; missing_nl = (not final) && ls <> []; time = 0. } in
  let a = mk old_s and b = mk new_s in
  let key (f : Textutil.dfile) = Array.mapi (fun i l -> l ^ if i = Array.length f.lines - 1 && f.missing_nl then "\000" else "") f.lines in
  let u = Textutil.format_unified ~context:3 a b (Textutil.blocks (Textutil.myers (key a) (key b))) in
  (* drop format_unified's ---/+++ lines: git's own go before *)
  match String.index_opt u '\n' with
  | Some i -> (match String.index_from_opt u (i + 1) '\n' with Some j -> String.sub u (j + 1) (String.length u - j - 1) | None -> "")
  | None -> ""

