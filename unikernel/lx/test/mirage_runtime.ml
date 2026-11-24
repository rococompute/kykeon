let registered = ref 0
let observed = ref []

let register_arg term =
  let ordinal = !registered in
  incr registered;
  let command = Cmdliner.Cmd.v (Cmdliner.Cmd.info "boot-fixture") term in
  fun () ->
    observed := ordinal :: !observed;
    match Cmdliner.Cmd.eval_value ~argv:[|"boot-fixture"|] command with
    | Ok (`Ok value) -> value
    | _ -> failwith "boot argument default failed to evaluate"
