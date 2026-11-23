(* Exact public setter at af220e0; no modeled storage or list policy. *)
open Shell
let set_channel io fd value = io.channels <- (fd, value) :: List.remove_assoc fd io.channels
