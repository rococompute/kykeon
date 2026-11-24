(* Exercise the production adapter with an instrumented guest, comparing
   exact primitive requests and partial effects before injected faults. *)
module A = Kernel_abi
module R = Ocaml_kernel_abi_reference
module Frozen = Kernel_abi_adapter.Make(R.Guest)

let instrumented = Kernel_abi_runtime.create R.Guest.memset R.Guest.set_u16 R.Guest.set_u32
  R.Guest.set_u64 R.Guest.poke R.Guest.get_u64

let check_route () =
  Guest.abi_memset := R.Guest.memset;
  Guest.abi_set_u16 := R.Guest.set_u16;
  Guest.abi_set_u32 := R.Guest.set_u32;
  Guest.abi_set_u64 := R.Guest.set_u64;
  Guest.abi_poke := R.Guest.poke;
  Guest.abi_get_u64 := R.Guest.get_u64

let against_frozen (writes, timespec) =
  let payload = Bytes.to_string (Bytes.of_string "borrowed") in
  let operations = [A.Abi_timestamp []; A.Abi_bytes (3, payload);
    A.Abi_timestamp [7; 8]; A.Abi_u64 (9, 10)] in
  let capture run =
    R.capture (fun a -> a) (fun () -> run (fun () -> R.Guest.timestamp 5.) operations) in
  let old, old_trace = capture Frozen.writes in
  let current, new_trace = capture writes in
  assert (old = current && old_trace = new_trace);
  List.iter (function `Bytes (_, value) -> assert (value == payload) | _ -> ()) new_trace;
  let reason = Failure (Bytes.to_string (Bytes.of_string "synchronous timestamp")) in
  let throw () = raise reason in
  let assert_throw invoke =
    match invoke () with
    | _ -> failwith "timestamp must throw before any subsequent write"
    | exception error -> assert (error == reason)
  in
  assert_throw (fun () -> writes throw operations);
  assert_throw (fun () -> Frozen.writes throw operations);
  let run read =
    R.capture (fun first ->
      R.Guest.reader := (fun second -> second lxor first);
      6) (fun () -> read 101)
  in
  assert (run timespec = run Frozen.timespec)

module Metric_memory = struct
  let calls = ref 0
  let observe () = incr calls
  let memset _ _ _ = observe ()
  let set_u16 _ _ = observe ()
  let set_u32 _ _ = observe ()
  let set_u64 _ _ = observe ()
  let poke _ _ = observe ()
  let get_u64 a = observe (); a lxor 0x10
end

module Frozen_metric = Kernel_abi_adapter.Make(Metric_memory)

let metric_compare () =
  let writes, timespec = Kernel_abi_runtime.create Metric_memory.memset Metric_memory.set_u16
    Metric_memory.set_u32 Metric_memory.set_u64 Metric_memory.poke Metric_memory.get_u64 in
  let operations = [A.Abi_zero (1, 20); A.Abi_u16 (2, 7); A.Abi_u32 (3, 9);
    A.Abi_u64 (4, 11); A.Abi_bytes (5, "x"); A.Abi_timestamp [6; 7; 8]] in
  let clock () = 3 in
  let measure call =
    Metric_memory.calls := 0;
    Gc.full_major ();
    let before = Gc.allocated_bytes () in
    for _ = 1 to 10_000 do ignore (Sys.opaque_identity (call ())) done;
    (int_of_float (Gc.allocated_bytes () -. before), !(Metric_memory.calls))
  in
  let compare label left right =
    let left_bytes, left_calls = measure left in
    let right_bytes, right_calls = measure right in
    Printf.printf "ABI %s metric frozen=%dB/%d calls source=%dB/%d calls\n%!"
      label left_bytes left_calls right_bytes right_calls;
    left_bytes = right_bytes && left_calls = right_calls
  in
  let same_write = compare "write" (fun () -> Frozen_metric.writes clock operations) (fun () -> writes clock operations) in
  let same_null = compare "null read" (fun () -> Frozen_metric.timespec 0) (fun () -> timespec 0) in
  let same_read = compare "read" (fun () -> Frozen_metric.timespec 11) (fun () -> timespec 11) in
  assert (same_write && same_null && same_read)

let write_scope () =
  let check run =
    let weak = Weak.create 1 in
    let observed = ref None in
    let make_operations () =
      let text = Bytes.to_string (Bytes.make 1024 'x') in
      Weak.set weak 0 (Some text);
      [A.Abi_bytes (1, text); A.Abi_timestamp []; A.Abi_u32 (2, 5)]
    in
    let timestamp () =
      Gc.full_major ();
      observed := Some (Weak.check weak 0);
      17
    in
    run timestamp (make_operations ());
    Gc.full_major ();
    (!observed, Weak.check weak 0)
  in
  let source, _ = Kernel_abi_runtime.create Metric_memory.memset Metric_memory.set_u16
    Metric_memory.set_u32 Metric_memory.set_u64 Metric_memory.poke Metric_memory.get_u64 in
  let old = check Frozen_metric.writes in
  let live = check source in
  assert (old = live && snd live = false)

let checked = ref 0
let same label expected actual =
  if expected <> actual then failwith ("kernel ABI trace differs: " ^ label);
  incr checked
let reader a = a lxor 0x12345678
let check (writes, timespec) ?failure address mode inode size timestamp device =
  let metadata = mode, inode, size, timestamp, device in
  same "stat"
    (R.capture ?failure reader (fun () -> R.write_stat address metadata))
    (R.capture ?failure reader (fun () -> writes (fun () -> R.Guest.timestamp timestamp)
      (A.stat_plan address mode inode size device)));
  same "statx"
    (R.capture ?failure reader (fun () -> R.write_statx address metadata))
    (R.capture ?failure reader (fun () -> writes (fun () -> R.Guest.timestamp timestamp)
      (A.statx_plan address mode inode size device)));
  same "uname"
    (R.capture ?failure reader (fun () -> R.uname_buf address))
    (R.capture ?failure reader (fun () -> writes (fun () -> assert false) (A.uname_plan address)));
  same "write timespec"
    (R.capture ?failure reader (fun () -> R.write_ts address size))
    (R.capture ?failure reader (fun () -> writes (fun () -> assert false) (A.timespec_plan address size)));
  same "read timespec"
    (R.capture ?failure reader (fun () -> R.ts_ns address))
    (R.capture ?failure reader (fun () -> timespec address))
let () =
  check_route ();
  against_frozen Kernel_abi_runtime.guest;
  against_frozen instrumented;
  metric_compare ();
  write_scope ();
  let compare_both ?failure address mode inode size timestamp device =
    List.iter (fun provider -> check provider ?failure address mode inode size timestamp device)
      [Kernel_abi_runtime.guest; instrumented; (Frozen.writes, Frozen.timespec)]
  in
  let edges = [min_int; min_int+1; -1000000001; -1; 0; 1; 8; 127; 128;
    255; 256; 511; 512; 513; 1000000000; max_int-1; max_int] in
  List.iter (fun address -> List.iter (fun size ->
    compare_both address max_int 42 size 1234.75 min_int
  ) edges) edges;
  List.iter (fun timestamp ->
    List.iter (fun failure -> compare_both ~failure max_int min_int (-1) max_int timestamp (-1))
      (List.init 24 Fun.id)) [0.; 1.; -1.; nan; infinity; neg_infinity; float_of_int max_int];
  let rng = Random.State.make [|0x4142494d; 0x534f4d41|] in
  let word () = Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60) in
  for _ = 1 to 10000 do
    let failure = if Random.State.bool rng then Some (Random.State.int rng 24) else None in
    compare_both ?failure (word ()) (word ()) (word ()) (word ()) (float_of_int (word ())) (word ())
  done;
  Printf.printf "PASS: %d ABI result/effect traces match OCaml, including signed boundaries, timestamp conversion order and injected faults.\n" !checked
