(* Frozen original field helpers with individual primitive tracing. *)
exception Fault of string
let events=ref []
let serial=ref 0
let fault=ref None
let emit name args text=events:=(name,args,text)::!events;let index= !serial in incr serial;if !fault=Some index then raise(Fault name)
module String=struct include String
 let length s=emit "length"[Stdlib.String.length s]"";Stdlib.String.length s
 let sub s off len=emit "sub"[off;len]"";Stdlib.String.sub s off len
 let index_opt s c=emit "index"[Char.code c]"";Stdlib.String.index_opt s c
 let index_from_opt s off c=emit "index_from"[off;Char.code c]"";Stdlib.String.index_from_opt s off c
 let map f s=emit "map"[Stdlib.String.length s]"";Stdlib.String.map f s
 let trim s=emit "trim"[]"";Stdlib.String.trim s
end
let int_of_string text=emit "int"[]text;Stdlib.int_of_string text
let octal s =
  let s = String.trim (String.map (fun c -> if c = '\000' then ' ' else c) s) in
  if s = "" then 0 else int_of_string ("0o" ^ s)

let cstr s = match String.index_opt s '\000' with Some i -> String.sub s 0 i | None -> s

(* pax records: "LEN key=value\n" *)
let pax s =
  let rec go i acc =
    if i >= String.length s then acc
    else
      match String.index_from_opt s i ' ' with
      | None -> acc
      | Some sp ->
          let len = int_of_string (String.sub s i (sp - i)) in
          let rec_ = String.sub s (sp + 1) (len - (sp - i) - 2) in
          let acc =
            match String.index_opt rec_ '=' with
            | Some e -> (String.sub rec_ 0 e, String.sub rec_ (e + 1) (String.length rec_ - e - 1)) :: acc
            | None -> acc
          in
          go (i + len) acc
  in
  go 0 []

