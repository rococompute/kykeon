(* Observe/reenter the native removal primitive without changing its body. *)
let before_remove=ref(fun()->())
let after_remove=ref(fun()->())
let reset()=before_remove:=(fun()->());after_remove:=(fun()->())
module List=struct
 include Stdlib.List
 let remove_assoc fd channels=
  (!before_remove)();let result=Stdlib.List.remove_assoc fd channels in
  (!after_remove)();result
end
