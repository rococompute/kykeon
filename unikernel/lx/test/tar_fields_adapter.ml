(* Strict native scalar/string operations for checked TAR field policy. *)
module P=Tar_fields
let native={P.native_length=String.length;native_sub=String.sub;native_index=String.index_opt;
 native_index_from=String.index_from_opt;native_map=String.map;native_trim=String.trim;native_int=int_of_string}
let octal=P.octal native
let cstr=P.cstr native
let pax_with native text=
 let rec run=function P.Pax_done value->value|action->run(P.step native action)in run(P.start text)
let pax=pax_with native
