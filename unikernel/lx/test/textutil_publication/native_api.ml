(* The host support library omits generated .mli files. Match the existing
   production interfaces where extraction casts overgeneralize inferred types.
   Both complete facade oracles use these same direct aliases, without wrappers. *)
module Textutil_diff=struct
 include Textutil_diff
 let myers : 'e array -> 'e array -> edit list = myers
 let native_blocks : edit list -> (int * int * int * int) list = native_blocks
 let native_range_u : int -> int -> string = native_range_u
 let native_range_n : int -> int -> string = native_range_n
end
module Textutil_diff_format=struct
 include Textutil_diff_format
 let format_normal : dfile -> dfile -> (int * int * int * int) list -> string = format_normal
end
module Textutil_checksum=struct
 include Textutil_checksum
 let digest : string -> string -> string = digest
end
