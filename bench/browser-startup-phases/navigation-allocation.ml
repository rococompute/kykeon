external allocation_ticks : unit -> int = "lx_allocation_ticks" [@@noalloc]
let allocation_stacks = Hashtbl.create 2048
let allocation_timestamps = Array.make 48000 0
let allocation_ids = Array.make 48000 0
let allocation_counts = Array.make 48000 0
let allocation_count = ref 0
let allocation_window n =
  let sample (a : Gc.Memprof.allocation) =
    let timestamp = allocation_ticks () in
    let id = match Hashtbl.find_opt allocation_stacks a.callstack with
      | Some id -> id
      | None -> let id = Hashtbl.length allocation_stacks in
                Hashtbl.add allocation_stacks a.callstack id; id in
    let i = !allocation_count in
    allocation_timestamps.(i) <- timestamp;
    allocation_ids.(i) <- id;
    allocation_counts.(i) <- a.n_samples;
    incr allocation_count;
    None in
  if n = 1 then
    ignore (Gc.Memprof.start ~sampling_rate:(1. /. 131072.) ~callstack_size:8
      { Gc.Memprof.null_tracker with alloc_minor = sample })
  else if n = 16 then begin
    Gc.Memprof.stop ();
    Hashtbl.iter (fun stack id ->
      Printf.printf "ALLOCSTACK %d %s\n" id
        (String.concat " | " (String.split_on_char '\n' (Printexc.raw_backtrace_to_string stack)))) allocation_stacks;
    for i=0 to !allocation_count-1 do
      Printf.printf "ALLOCTIME %d %d %d\n" allocation_timestamps.(i) allocation_ids.(i) allocation_counts.(i)
    done;
    Printf.printf "ALLOCEND %d\n%!" !allocation_count
  end
