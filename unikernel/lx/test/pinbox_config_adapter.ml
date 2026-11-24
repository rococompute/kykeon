(* File I/O and unbounded interpretation of checked configuration effects.
   The original hosts read uses Lwt.map: continuation faults become failed
   promises, while invoking the read itself remains outside that catch. *)
module P = Pinbox_config
let rec run_with read_file failure = function
 | P.Return value -> Lwt.return value
 | P.Failed message -> raise (failure message)
 | P.Read_file (path,next) -> Lwt.bind (read_file path) (fun value -> run_with read_file failure (next value))
 | P.Map_file (path,next) ->
   let read = read_file path in
   Lwt.map (fun value -> match next value with
    | P.Inl result -> result | P.Inr message -> raise (failure message)) read
let configured read_file failure env = run_with read_file failure (P.configured int_of_string_opt env)
let resolve read_file failure host = run_with read_file failure (P.resolve int_of_string_opt host Fun.id)
