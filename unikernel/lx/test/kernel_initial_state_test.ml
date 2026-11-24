let snapshot procs next_pid console_tty syscalls init_pid =
  Hashtbl.length procs, (Hashtbl.stats procs).num_buckets,
  !next_pid, Option.is_none !console_tty, !syscalls, !init_pid

let wait_and_notify changed notify =
  let pending = Lwt_condition.wait changed in
  assert (Lwt.is_sleeping pending);
  notify ();
  assert (Lwt.state pending = Lwt.Return ())

let check_exit task wake =
  assert (Lwt.is_sleeping task);
  let suspended = Lwt.task () in
  let key = Lwt.new_key () in
  let witness = ref None in
  let finished = Lwt.with_value key (Some "parked") (fun () ->
    Lwt.bind task (fun status ->
      witness := Some (status, Lwt.get key);
      fst suspended)) in
  let status = -17 in
  Lwt.wakeup_later wake status;
  assert (!witness = Some (status, Some "parked"));
  assert (Lwt.is_sleeping finished);
  Lwt.wakeup (snd suspended) ();
  assert (Lwt.state finished = Lwt.Return ())

let () =
  let module Old = Frozen_kernel_initial_state in
  let state = Kernel_initial_state.initial in
  assert (snapshot state.procs state.next_pid state.console_tty state.syscalls state.init_pid =
          snapshot Old.procs Old.next_pid Old.console_tty Old.syscalls Old.init_pid);
  assert (state.next_pid != state.init_pid && state.syscalls != state.init_pid);
  state.next_pid := 82;
  assert (!(state.init_pid) = 0 && !(state.syscalls) = 0);
  assert (!(state.action_hook) == Stubs.run && !(Old.action_hook) == Stubs.run);
  wait_and_notify Old.changed Old.notify;
  wait_and_notify state.changed state.notify;
  check_exit Old.init_exit Old.init_exit_u;
  check_exit state.init_exit state.init_exit_u;
  print_endline "PASS: kernel initial registry sizing, mutable aliases, direct action hook, condition broadcast and saved exit context match frozen OCaml."
