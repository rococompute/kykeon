(* Frozen public helpers at 00b07c0; real io/channel records are unchanged. *)
open Shell
let channel io fd = Option.value ~default:{ input = io.read fd; output = io.write fd } (List.assoc_opt fd io.channels)
let read_fd io fd n = (channel io fd).input n
let write_fd io fd s = (channel io fd).output s
