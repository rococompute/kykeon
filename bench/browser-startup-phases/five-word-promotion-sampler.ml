let five_sites = Hashtbl.create 64
let five_counts (a : Gc.Memprof.allocation) =
  if a.size <> 5 then None else
  let counts = match Hashtbl.find_opt five_sites a.callstack with
    | Some counts -> counts
    | None -> let counts = Array.make 5 0 in
              Hashtbl.add five_sites a.callstack counts; counts
  in Some counts
let allocation_window n =
  let allocate index a =
    match five_counts a with
    | None -> None
    | Some counts -> counts.(index) <- counts.(index) + 1; Some counts in
  if n = 1 then
    ignore (Gc.Memprof.start ~sampling_rate:(1. /. 4096.) ~callstack_size:12
      {alloc_minor = allocate 0; alloc_major = allocate 1;
       promote = (fun counts -> counts.(2) <- counts.(2) + 1; Some counts);
       dealloc_minor = (fun counts -> counts.(3) <- counts.(3) + 1);
       dealloc_major = (fun counts -> counts.(4) <- counts.(4) + 1)})
  else if n = 16 then begin
    Gc.Memprof.stop ();
    Hashtbl.iter (fun stack c ->
      Printf.printf "FIVESITE %d %d %d %d %d %s\n" c.(0) c.(1) c.(2) c.(3) c.(4)
        (String.concat " | " (String.split_on_char '\n' (Printexc.raw_backtrace_to_string stack)))) five_sites;
    Printf.printf "FIVESITEEND %d\n%!" (Hashtbl.length five_sites)
  end
