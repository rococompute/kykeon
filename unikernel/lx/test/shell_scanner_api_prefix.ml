(* Observe native string-length boundaries without changing scanner bodies. *)
module String = struct
 include Stdlib.String
 let length_hook = ref Stdlib.String.length
 let length text = (!length_hook) text
end
