let allocation_stacks = Hashtbl.create 512
let record_sample kind sample =
  let stack = Printexc.raw_backtrace_to_string sample.Gc.Memprof.callstack in
  let key = kind, stack in
  let old = Option.value ~default:0 (Hashtbl.find_opt allocation_stacks key) in
  Hashtbl.replace allocation_stacks key (old + sample.Gc.Memprof.n_samples);
  None

let allocation_profile =
  Gc.Memprof.start ~sampling_rate:0.00001 ~callstack_size:12
    { Gc.Memprof.null_tracker with alloc_minor = record_sample "minor";
                                   alloc_major = record_sample "major" }

let () =
  at_exit (fun () ->
    Gc.Memprof.stop ();
    Hashtbl.iter (fun (kind, stack) n ->
      Printf.eprintf "GCSTACK %s %d %S\n" kind n stack) allocation_stacks;
    flush stderr)
