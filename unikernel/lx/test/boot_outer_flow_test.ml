let old_flow setup get_env merge initialize_jj run =
  setup (fun size count workspace ->
    let environment = merge (get_env ()) in
    Lwt.bind (initialize_jj environment) (fun () -> run size count environment workspace))

let status promise =
  match Lwt.state promise with
  | Lwt.Return () -> "ready"
  | Lwt.Sleep -> "pending"
  | Lwt.Fail fault -> Printexc.to_string fault

let observe flow setup_mode jj_mode run_mode fault_stage cancel =
  let trace = ref [] in
  let key = Lwt.new_key () in
  let note stage = trace := (stage,Lwt.get key) :: !trace in
  let thrown = Failure "outer invocation" and rejected = Failure "outer rejection" in
  let device_ready, wake_device = Lwt.task () and jj_ready, wake_jj = Lwt.task () in
  let run_ready, wake_run = Lwt.task () in
  let install promise mark = Lwt.on_cancel promise (fun () -> note mark) in
  install device_ready "cancel-setup";
  install jj_ready "cancel-jj";
  install run_ready "cancel-run";
  let workspace = Some (ref 9) and operands = [Bytes.to_string (Bytes.of_string "K=V")] in
  let environment = "PATH=fixture" :: operands in
  let setup continue =
    note "setup";
    if setup_mode = 0 then continue 3 4 workspace else
    Lwt.bind device_ready (fun () -> continue 3 4 workspace) in
  let get_env () =
    note "get-live-env";
    if fault_stage = 1 then raise thrown;
    operands in
  let merge extra =
    note "merge-env";
    assert (extra == operands);
    if fault_stage = 2 then raise thrown;
    environment in
  let initialize input =
    note "jj";
    assert (input == environment);
    if fault_stage = 3 then raise thrown;
    match jj_mode with
    | 0 -> Lwt.return_unit
    | 1 -> jj_ready
    | _ -> Lwt.fail rejected in
  let run size count input saved =
    note "run";
    assert (size=3 && count=4 && input == environment && saved == workspace);
    if fault_stage = 4 then raise thrown;
    match run_mode with
    | 0 -> Lwt.return_unit
    | 1 -> run_ready
    | _ -> Lwt.fail rejected in
  let invoke =
    Lwt.with_value key (Some "startup") (fun () ->
      try Ok (flow setup get_env merge initialize run) with error -> Error error) in
  let snapshot () =
    let phase =
      match invoke with
      | Ok promise -> status promise
      | Error error -> "thrown:" ^ Printexc.to_string error in
    phase,List.rev !trace in
  let initial = snapshot () in
  let settle promise wake =
    if Lwt.is_sleeping promise then
      Lwt.with_value key (Some "provider") (fun () -> Lwt.wakeup wake ()) in
  if cancel = 0 then Result.iter Lwt.cancel invoke;
  settle device_ready wake_device;
  let after_setup = snapshot () in
  if cancel = 1 then Result.iter Lwt.cancel invoke;
  settle jj_ready wake_jj;
  let after_jj = snapshot () in
  if cancel = 2 then Result.iter Lwt.cancel invoke;
  settle run_ready wake_run;
  initial,after_setup,after_jj,snapshot ()

let lifetime flow =
  let owner = Weak.create 1 and merged = Weak.create 1 in
  let boot, wake_boot = Lwt.task () and jj, wake_jj = Lwt.task () in
  let run, wake_run = Lwt.task () in
  let collect () =
    Gc.full_major ();
    Gc.full_major ();
    Weak.check owner 0,Weak.check merged 0 in
  let start () =
    let workspace = Bytes.make 128 'w' in
    Weak.set owner 0 (Some workspace);
    let setup complete =
      Lwt.bind boot (fun () -> complete 1 2 (Some workspace)) in
    let get_env () = [] in
    let merge _ =
      let marker = [Bytes.to_string (Bytes.make 128 'e')] in
      Weak.set merged 0 (Some marker);
      marker in
    flow setup get_env merge (fun _ -> jj) (fun _ _ _ _ -> run) in
  let result = start () in
  let boot_pending = collect () in
  Lwt.wakeup wake_boot ();
  let jj_pending = collect () in
  Lwt.wakeup wake_jj ();
  let run_pending = collect () in
  Lwt.wakeup wake_run ();
  assert (Lwt.state result = Lwt.Return ());
  boot_pending,jj_pending,run_pending,collect ()

let () =
  let cases = ref 0 in
  for setup = 0 to 1 do
    for jj = 0 to 2 do
      for run = 0 to 2 do
        for fault = 0 to 4 do
          for cancel = -1 to 2 do
            let baseline = observe old_flow setup jj run fault cancel in
            let candidate = observe Boot_outer_flow.start setup jj run fault cancel in
            if baseline <> candidate then
              failwith (Printf.sprintf "outer boot phases differ for %d/%d/%d/%d/%d" setup jj run fault cancel);
            incr cases
          done
        done
      done
    done
  done;
  if lifetime old_flow <> lifetime Boot_outer_flow.start then
    failwith "outer boot borrowed workspace/environment lifetimes differ";
  Printf.printf "PASS: %d outer boot result, live environment, alias, fault, cancellation and Lwt context comparisons\n" !cases
