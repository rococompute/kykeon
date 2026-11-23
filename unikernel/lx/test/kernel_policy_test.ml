(* Differential checks of policies moved from the largest remaining module,
   kernel.ml. Guest operations are checked separately in the actual image. *)
module P = Kernel_policy
module R = Ocaml_kernel_reference
let source = function
  | R.Always -> P.Poll_always | R.Tty r -> P.Poll_tty r
  | R.PipeR (n, w) -> P.Poll_pipe_read (n, w)
  | R.PipeW (n, r) -> P.Poll_pipe_write (n, r)
  | R.Sockpair (n, w, tx) -> P.Poll_socketpair (n, w, tx)
  | R.Event n -> P.Poll_event n | R.Timer (t, d, n) -> P.Poll_timer (t, d, n)
  | R.Epoll r -> P.Poll_epoll r | R.Datagram q -> P.Poll_datagram q
  | R.Stream (n, e, err, c) -> P.Poll_stream (n, e, err, c)
let flat ((a, b), c) = a, b, c
let triples items = List.map (fun (a, b, c) -> ((a, b), c)) items
let readiness = ref 0 and epoll = ref 0 and memory = ref 0 and waits = ref 0 and scalars = ref 0
let edges = [min_int; min_int + 1; -65; -64; -1; 0; 1; 4; 9; 63; 64;
  65535; 65536; 65537; 0xffffffff; max_int - 1; max_int]
let requests = [0; 1; 4; 5; 0x10; 0x2000; 0x2005; 1 lsl 30;
  1 lsl 31; (1 lsl 31) lor 0x2005; (1 lsl 30) lor 1; max_int; min_int]
let check_poll state =
  let expected = R.poll state in
  let actual = flat (P.poll_state (source state)) in
  assert (expected = actual);
  let r, w, h = expected in
  List.iter (fun events -> assert (R.ready_mask expected events = P.ready_mask r w h events)) requests;
  incr readiness
let check_memory ranges mappings address size =
  assert (R.remove_ranges address size ranges = P.remove_ranges address size ranges);
  assert (R.in_resv address ranges = P.in_reservations address ranges);
  assert (R.map_len_at ranges address = P.map_len_at ranges address);
  assert (R.shared_lookup mappings address size = P.shared_lookup (triples mappings) address size);
  assert (R.mirror_plan mappings address size = List.map flat (P.mirror_plan (triples mappings) address size));
  incr memory
let check_wait alive condition pending deadline now =
  let expected = R.wait_once ~alive ~deadline ~condition ~pending ~now in
  let events = ref [] in
  let record_event e = events := e :: !events in
  let rec perform = function
    | P.Wait_dead -> `Dead | P.Wait_result value -> `Ok value
    | P.Wait_interrupted -> `Intr | P.Wait_timeout -> `Timeout
    | P.Wait_condition next -> record_event `Condition; perform (next condition)
    | P.Wait_signals next -> record_event `Signals; perform (next pending)
    | P.Wait_clock next -> record_event `Clock; perform (next now)
    | P.Wait_pause delay -> `Pause delay
  in
  let result = perform (P.wait_step alive deadline) in
  assert (expected = (result, List.rev !events)); incr waits
let () =
  List.iter check_poll [R.Always; R.Tty true; R.Tty false; R.Epoll true; R.Epoll false;
    R.Datagram true; R.Datagram false];
  List.iter (fun a ->
    check_poll (R.Event a);
    assert (R.u32 a = P.u32 a && R.s32 a = P.s32 a); incr scalars;
    List.iter (fun b ->
      check_poll (R.PipeR (a, b)); check_poll (R.PipeW (a, b));
      assert (P.timer_needs_clock a b = (not (a > 0) && b > 0));
      List.iter (fun c -> check_poll (R.Sockpair (a, b, c)); check_poll (R.Timer (a, b, c))) edges;
      List.iter (fun eof -> List.iter (fun connected -> check_poll (R.Stream (a, eof, b, connected))) [false; true]) [false; true];
      List.iter (fun signal -> assert (R.deliverable a [signal] = P.signals_deliverable a [signal])) edges;
      check_memory [a, b; 0, 4096; b, a] [a, b, 0; b, a, max_int] a b
    ) edges
  ) edges;
  List.iter (fun events -> List.iter (fun current -> List.iter (fun previous ->
    List.iter (fun (generation, lastgen) ->
      assert (R.epi_events events current previous generation lastgen = P.epoll_events events current previous generation lastgen);
      incr epoll) [0, 0; 0, 1; 1, 0; min_int, max_int]
  ) requests) requests) requests;
  List.iter (fun alive -> List.iter (fun condition -> List.iter (fun pending ->
    List.iter (fun deadline -> List.iter (check_wait alive condition pending deadline) edges) edges
  ) [false; true]) [None; Some 0; Some 17]) [false; true];
  let rng = Random.State.make [|0x4b45524e; 0x534f4d41|] in
  let random_word () =
    if Random.State.int rng 4 = 0 then List.nth edges (Random.State.int rng (List.length edges))
    else Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60)
  in
  for _ = 1 to 20000 do
    let a = random_word () and b = random_word () and c = random_word () in
    let ranges = List.init (Random.State.int rng 16) (fun _ -> random_word (), random_word ()) in
    let mappings = List.map (fun (s, n) -> s, n, random_word ()) ranges in
    check_memory ranges mappings a b;
    assert (P.u32 a = R.u32 a && P.s32 a = R.s32 a); incr scalars;
    assert (P.timer_deadline (List.map fst ranges) = R.timer_deadline (List.map fst ranges));
    assert (P.signals_deliverable a (List.map fst ranges) = R.deliverable a (List.map fst ranges));
    assert (P.epoll_events a b c a c = R.epi_events a b c a c); incr epoll
  done;
  assert (P.timer_deadline [] = max_int);
  Printf.printf "PASS: %d readiness, %d epoll, %d memory, %d wait-order and %d scalar cases match OCaml.\n"
    !readiness !epoll !memory !waits !scalars
