(* Exact af220e0 public setter with only the native List namespace observed. *)
open Shell_set_channel_production
module List=Shell_set_channel_trace.List
let set_channel io fd value = io.channels <- (fd, value) :: List.remove_assoc fd io.channels
