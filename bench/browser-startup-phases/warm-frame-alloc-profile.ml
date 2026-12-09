let profile = ref None
let sampled_sites = Hashtbl.create 1024
let start_words = ref 0.
let sample_minor (a : Gc.Memprof.allocation) =
  let prior = Option.value (Hashtbl.find_opt sampled_sites a.callstack) ~default:0 in
  Hashtbl.replace sampled_sites a.callstack (prior + a.n_samples); None
let pre_alloc_syscall = syscall
let syscall th nr =
  if nr <> 9992 then pre_alloc_syscall th nr else begin
    (match !profile with
    | None ->
      Hashtbl.clear sampled_sites;
      profile := Some (Gc.Memprof.start ~sampling_rate:(1. /. 65536.) ~callstack_size:12
        {Gc.Memprof.null_tracker with alloc_minor=sample_minor});
      start_words := Gc.minor_words ()
    | Some p ->
      let words = Gc.minor_words () -. !start_words in
      Gc.Memprof.stop (); Gc.Memprof.discard p; profile := None;
      Hashtbl.iter (fun bt samples ->
        let slots = Option.value (Printexc.backtrace_slots bt) ~default:[||] in
        let names = Array.map (fun s -> Option.value (Printexc.Slot.name s) ~default:"?") slots in
        Printf.printf "FRAME_ALLOC %d %s\n" samples (String.concat "|" (Array.to_list names))) sampled_sites;
      Printf.printf "FRAME_ALLOC_WORDS %.0f\n%!" words);
    Lwt.return 0
  end

