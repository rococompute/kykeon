(* Exercise the production adapter with an instrumented guest, comparing
   exact primitive requests and partial effects before injected faults. *)
module A = Kernel_abi
module R = Ocaml_kernel_abi_reference
module Native = Kernel_abi_adapter.Make(R.Guest)
let checked = ref 0
let same label expected actual =
  if expected <> actual then failwith ("kernel ABI trace differs: " ^ label);
  incr checked
let reader a = a lxor 0x12345678
let check ?failure address mode inode size timestamp device =
  let metadata = mode, inode, size, timestamp, device in
  same "stat"
    (R.capture ?failure reader (fun () -> R.write_stat address metadata))
    (R.capture ?failure reader (fun () -> Native.writes (fun () -> R.Guest.timestamp timestamp)
      (A.stat_plan address mode inode size device)));
  same "statx"
    (R.capture ?failure reader (fun () -> R.write_statx address metadata))
    (R.capture ?failure reader (fun () -> Native.writes (fun () -> R.Guest.timestamp timestamp)
      (A.statx_plan address mode inode size device)));
  same "uname"
    (R.capture ?failure reader (fun () -> R.uname_buf address))
    (R.capture ?failure reader (fun () -> Native.writes (fun () -> assert false) (A.uname_plan address)));
  same "write timespec"
    (R.capture ?failure reader (fun () -> R.write_ts address size))
    (R.capture ?failure reader (fun () -> Native.writes (fun () -> assert false) (A.timespec_plan address size)));
  same "read timespec"
    (R.capture ?failure reader (fun () -> R.ts_ns address))
    (R.capture ?failure reader (fun () -> Native.timespec address))
let () =
  let edges = [min_int; min_int+1; -1000000001; -1; 0; 1; 8; 127; 128;
    255; 256; 511; 512; 513; 1000000000; max_int-1; max_int] in
  List.iter (fun address -> List.iter (fun size ->
    check address max_int 42 size 1234.75 min_int
  ) edges) edges;
  List.iter (fun timestamp ->
    List.iter (fun failure -> check ~failure max_int min_int (-1) max_int timestamp (-1))
      (List.init 24 Fun.id)) [0.; 1.; -1.; nan; infinity; neg_infinity; float_of_int max_int];
  let rng = Random.State.make [|0x4142494d; 0x534f4d41|] in
  let word () = Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60) in
  for _ = 1 to 10000 do
    let failure = if Random.State.bool rng then Some (Random.State.int rng 24) else None in
    check ?failure (word ()) (word ()) (word ()) (word ()) (float_of_int (word ())) (word ())
  done;
  Printf.printf "PASS: %d ABI result/effect traces match OCaml, including signed boundaries, timestamp conversion order and injected faults.\n" !checked
