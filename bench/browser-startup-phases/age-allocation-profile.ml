let allocation_sites = Hashtbl.create 2048
let allocation_window n =
  let sample (a : Gc.Memprof.allocation) =
    let key = a.callstack in
    Hashtbl.replace allocation_sites key
      (a.n_samples + Option.value (Hashtbl.find_opt allocation_sites key) ~default:0);
    None in
  if n = 1 || n = 56 then begin
    Hashtbl.clear allocation_sites;
    ignore (Gc.Memprof.start ~sampling_rate:(1. /. 32768.) ~callstack_size:4
      { Gc.Memprof.null_tracker with alloc_minor = sample })
  end else if n = 9 || n = 64 then begin
    Gc.Memprof.stop ();
    Hashtbl.iter (fun stack samples ->
      Printf.printf "AGEALLOC %d %d %s\n" n samples
        (String.concat " | " (String.split_on_char '\n' (Printexc.raw_backtrace_to_string stack)))) allocation_sites;
    Printf.printf "AGEEND %d\n%!" n
  end
