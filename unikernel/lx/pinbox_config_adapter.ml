(* File I/O and unbounded interpretation of checked configuration effects. *)
module P = Pinbox_config
let rec run_with read_file failed = function
 | P.Return value -> Lwt.return value
 | P.Failed message -> failed message
 | P.Read_file (path,next) -> Lwt.bind (read_file path) (fun value -> run_with read_file failed (next value))
let configured read_file failed env = run_with read_file failed (P.configured int_of_string_opt env)
let resolve read_file failed host = run_with read_file failed (P.resolve int_of_string_opt host (fun value -> P.Return value))
