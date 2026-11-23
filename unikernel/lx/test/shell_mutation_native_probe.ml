(* Offline fault/mutation hook around one native primitive. Both the exact raw
   oracle and extracted production glue use this same facade in targeted tests. *)
let parent_hook=ref(fun(_ : string)->())
module Vfs=struct
 include Vfs
 let parent ~cwd path= !parent_hook path;Vfs.parent~cwd path
end
