(* Exact public helper bodies from pre-port 9974b4f. *)
include Shell
open Lwt.Infix
let natural_index value = if value < 0 then invalid_arg "negative shell index" else value
let io_get io key =
  match State.value_get int_of_string_opt string_of_int Fun.id natural_index io.state key with
  | State.Value_found value -> value
  | State.Value_failure message -> failwith message
  | State.Value_invalid message -> invalid_arg message

let parameter_value ~nounset ~pos ~get ~set ~word ~pattern ~arith ~report_error spec =
  let module E = Shell_expand in
  let checked_nat value = if value < 0 then invalid_arg "shell expansion index" else value in
  let rec perform = function
    | E.Parameter_done value -> Lwt.return value
    | E.Parameter_get (name, continue) -> perform (continue (get name))
    | E.Parameter_set (name, value, continue) -> set name value; perform continue
    | E.Parameter_word (text, continue) -> word text >>= fun value -> perform (continue value)
    | E.Parameter_pattern (text, continue) -> pattern text >>= fun value -> perform (continue value)
    | E.Parameter_arith (text, continue) ->
        let result = try Some (arith text) with Arith_error _ -> None in
        perform (continue result)
    | E.Parameter_unbound name -> raise (Unbound name)
    | E.Parameter_fatal (message, status) -> report_error message >>= fun () -> Lwt.fail (Exit_shell status)
  in
  perform (E.parameter_value string_of_int Fun.id checked_nat nounset pos spec)

let encode src =
  match Shell_encode.encode src with
  | Some word -> word
  | None -> invalid_arg "shell word encoding budget exhausted"

let parse_tokens toks =
  match Syntax.parse toks with
  | Some (script, _) -> Some script
  | None -> None

