let allocation_sites = Hashtbl.create 1024
let record_allocation heap (allocation : Gc.Memprof.allocation) =
  let stack = Printexc.raw_backtrace_to_string allocation.callstack in
  let key = heap, stack in
  let old = Option.value (Hashtbl.find_opt allocation_sites key) ~default:0 in
  Hashtbl.replace allocation_sites key (old + allocation.n_samples);
  None
let allocation_window n =
  if n = 1 then ignore (Gc.Memprof.start ~sampling_rate:(1. /. 65536.) ~callstack_size:4
    { Gc.Memprof.null_tracker with alloc_minor = record_allocation "minor";
                                   alloc_major = record_allocation "major" })
  else if n = 9 then begin
    Gc.Memprof.stop ();
    Hashtbl.iter (fun (heap, stack) count ->
      Printf.printf "ALLOCSITE %s %d %s\n" heap count
        (String.concat " | " (String.split_on_char '\n' stack))) allocation_sites;
    flush stdout
  end
