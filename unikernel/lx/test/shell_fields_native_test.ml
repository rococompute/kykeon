module Policy = Shell_fields
module Frozen = Shell_fields_adapter
module Fresh = Shell_fields_native

let check ok label = if not ok then failwith label
let context = Lwt.new_key ()
let exact_error = Failure (Bytes.to_string (Bytes.of_string "marked provider fault"))
let gc () = Gc.full_major (); Gc.full_major ()
let weak value = let slot = Weak.create 1 in Weak.set slot 0 (Some value); slot
let live slot = Weak.check slot 0
let marker kind text = "\001" ^ String.make 1 kind ^ text ^ "\002"

let frozen_marked variable command arithmetic environment split ifs text =
  Frozen.marked ~variable ~command ~arithmetic ~environment ~split ~ifs text

let real_providers () =
  let names = List.map (fun value -> Bytes.to_string (Bytes.of_string value)) ["alpha"; "beta"] in
  let directory = ref 0 in
  let lookup path = if path = "" then Some (Policy.Path_directory directory) else None in
  let entries node =
    check (node == directory) "entries received a copied directory handle";
    incr node;
    names in
  let verify name run =
    let before = !directory in
    let actual = run lookup entries "*" in
    check (!directory = before + 1) (name ^ " lookup/entries order");
    check (List.equal (==) names actual) (name ^ " copied borrowed directory names") in
  verify "frozen" (fun lookup entries pattern -> Frozen.paths ~lookup ~entries pattern);
  verify "generated" Fresh.paths;
  let pattern = Bytes.to_string (Bytes.of_string "unaltered pattern") in
  let action () =
    Policy.Fields_glob (pattern, fun returned ->
      check (returned == names) "glob continuation received a copied list";
      Policy.Fields_done returned) in
  let glob actual = check (actual == pattern) "glob provider received a copied pattern"; names in
  check (Frozen.fields glob (action ()) == names) "frozen field result lost alias";
  check (Fresh.fields glob (action ()) == names) "generated field result lost alias";
  check (Fresh.fields (fun _ -> assert false) (Policy.Fields_done names) == names)
    "closed field result lost its list spine"

let[@inline never] field_scope run =
  let observations = ref [] and first = ref (Weak.create 1) in
  let observe phase = gc (); observations := (phase, live !first) :: !observations in
  let[@inline never] prepare () =
    let initial = Bytes.to_string (Bytes.of_string "initial") in
    first := weak initial;
    Policy.Fields_glob (initial, fun paths ->
      observe "first result";
      Policy.Fields_glob ("next", fun received ->
        observe "next result";
        Policy.Fields_done (paths @ received))) in
  let glob value =
    observe ("lookup " ^ value);
    [String.length value |> string_of_int] in
  let result = run glob (prepare ()) in
  observe "after completion";
  result, List.rev !observations

let marked_phases engine mode =
  let events = ref [] and pending = Queue.create () and child = ref [] in
  let payload = ref (Weak.create 1) and environment_pair = ref (Weak.create 1) in
  let event name text =
    events := (Lwt.get context, name, Bytes.to_string (Bytes.of_string text)) :: !events in
  let prepare () =
    let owner = ref 0 in
    let scope = weak owner in
    let provider label text =
      ignore (Sys.opaque_identity owner);
      event label text;
      if label = "variable" then payload := weak text;
      if mode = 1 && label = "variable" then raise exact_error;
      if mode = 2 && label = "variable" then Lwt.fail exact_error
      else if mode < 3 then Lwt.return text
      else
        let promise, wake = Lwt.task () in
        child := promise :: !child;
        Lwt.on_cancel promise (fun () -> event "cancel" label);
        Queue.add (fun () ->
          if Lwt.is_sleeping promise then if mode = 4 then Lwt.wakeup_exn wake exact_error
          else Lwt.wakeup wake "borrowed response") pending;
        promise in
    let environment () =
      event "environment" "";
      let cwd = Bytes.to_string (Bytes.of_string "cwd") in
      let pair = Sys.opaque_identity (cwd, ["HOME", "home path"]) in
      environment_pair := weak pair;
      pair in
    let word = marker 'v' "borrowed var" ^ marker 't' "" ^ marker 'c' "command" ^ marker 'A' "arith" in
    let result =
      try `Promise (Lwt.with_value context (Some 73) (fun () ->
        engine (provider "variable") (provider "command") (provider "arithmetic")
          environment true " " word))
      with exn when exn == exact_error -> `Exact_throw in
    scope, result in
  let scope, result = prepare () in
  let inspect () =
    gc ();
    let phase =
      match result with
      | `Exact_throw -> `Thrown
      | `Promise promise ->
         match Lwt.state promise with
         | Lwt.Sleep -> `Pending
         | Lwt.Return mark -> `Marked mark.Policy.marked_text
         | Lwt.Fail exn when exn == exact_error -> `Exact_failure
         | Lwt.Fail Lwt.Canceled -> `Cancelled
         | Lwt.Fail exn -> raise exn in
    let shared = match result with
      | `Exact_throw -> false
      | `Promise promise -> List.exists (fun p -> Obj.repr p == Obj.repr promise) !child in
    phase, shared, live scope, live !payload, live !environment_pair, List.rev !events in
  let phases = ref [inspect ()] in
  (if mode = 5 then match result with `Promise promise -> Lwt.cancel promise | _ -> ());
  phases := inspect () :: !phases;
  while not (Queue.is_empty pending) do
    Lwt.with_value context (Some 99) (Queue.take pending);
    phases := inspect () :: !phases
  done;
  List.rev !phases

let[@inline never] allocation engine input =
  Gc.full_major ();
  let before = Gc.allocated_bytes () in
  let unexpected _ = failwith "plain word called a provider" in
  let value = engine unexpected unexpected unexpected unexpected false " " input in
  check (match Lwt.state value with Lwt.Return v -> v.Policy.marked_text = input | _ -> false)
    "plain marked result changed";
  Gc.allocated_bytes () -. before

let () =
  real_providers ();
  let expected = field_scope Frozen.fields in
  check (field_scope Fresh.fields = expected) "field callback Weak phases differ";
  for mode = 0 to 5 do
    let old = marked_phases frozen_marked mode in
    let current = marked_phases Fresh.marked mode in
    if old <> current then begin
      let render version =
        List.iter (fun (phase, shared, owner, payload, env, events) ->
          let phase = match phase with
            | `Thrown -> "throw" | `Pending -> "pending" | `Marked text -> text
            | `Exact_failure -> "rejected" | `Cancelled -> "cancelled" in
          Printf.eprintf "%s %S shared=%b owner=%b payload=%b pair=%b calls=%d\n"
            version phase shared owner payload env (List.length events)) in
      render "frozen" old;
      render "generated" current;
      failwith (Printf.sprintf "marked lifetime/callback phases differ in mode %d" mode)
    end;
    if mode = 3 then begin
      let _, _, _, _, _, events = List.hd (List.rev old) in
      check (List.exists (fun (_, name, _) -> name = "arithmetic") events)
        "marked fixture did not advance through all providers"
    end
  done;
  let input = String.make 250000 'x' in
  let old = allocation frozen_marked input and current = allocation Fresh.marked input in
  check (current <= old +. 4096.) "marked pure progression amplified allocation";
  Printf.printf "Shell fields: marked 250k allocation %.0f/%.0f bytes (raw/generated)\n" old current;
  print_endline "Shell fields frozen and generated route agree on callback identities, exact faults, cancellation and Weak phases."
