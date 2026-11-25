open Kernel_proc_layout.Layout
module O = Kernel_shared_maps_frozen
module P = Kernel_process

let require message passed = if not passed then failwith message

let ranges, (lookup, (mirror_effects, mirror)) = Kernel_shared_maps.shared O.shared_maps Guest.poke
let add_map, (remove_range, map_len_at) = Kernel_shared_maps.process_maps O.Mem.release
let page = Kernel_shared_maps.page_for O.memory_effects

let check_shared get_range get_mapping effects write =
  Hashtbl.clear O.shared_maps;
  require "absent range and empty entry remain distinct in the registry"
    (get_range 5=[] && get_mapping 5 0 4=None);
  Hashtbl.replace O.shared_maps 5 [];
  require "empty range remains quiet" (get_range 5=[] && get_mapping 5 0 0=None);
  let ranges' = [0,8,100;2,5,200;4,1,300] in
  Hashtbl.replace O.shared_maps 5 ranges';
  require "read newly installed raw flat entries in order"
    (get_range 5=[(0,8),100;(2,5),200;(4,1),300] && get_mapping 5 3 2=Some 103);
  require "query and mirror share one live provider" (effects.Kernel_sysio.MirrorBindings.mirror_ranges==get_range);
  require "read-only lookup retains exact stored list" (Hashtbl.find O.shared_maps 5==ranges');
  let poke_prev = !(Guest.abi_poke) in
  Fun.protect ~finally:(fun () -> Guest.abi_poke := poke_prev) (fun () ->
    let calls = ref [] in
    Guest.abi_poke := (fun address text ->
      calls := (address,text) :: !calls;
      Hashtbl.replace O.shared_maps 5 [0,9,900]);
    write 5 1 "abcdef";
    require "mirror keeps one ordered snapshot through reentrant poke"
      (List.rev !calls=[101,"abcdef";200,"bcdef";300,"d"]);
    calls := [];
    write 5 2 "cd";
    require "next mirror sees live mutation" (List.rev !calls=[902,"cd"]);
    let foreign = Failure "foreign pore" in
    Guest.abi_poke := (fun _ _ -> raise foreign);
    require "mirror propagates exact raw exception"
      (try write 5 2 "x"; false with error -> error==foreign))

let check_maps add remove find hvm_page =
  let p = {process_state=P.initial 31 None (Hashtbl.create 4) (Hashtbl.create 4)} in
  let fd = p.process_state.P.proc_fds and sigact = p.process_state.P.proc_sigact in
  let older = 900,47 in
  let old_list = [older] in
  p.process_state <- P.with_maps p.process_state old_list;
  let add_live = add p and lookup_live = find p and page_live = hvm_page p in
  add_live 140 30;
  require "insert prepends and borrows old spine"
    (match p.process_state.P.proc_maps with (140,30)::tail -> tail==old_list | _ -> false);
  require "length lookup observes new owner" (lookup_live 140=Some 30 && lookup_live 900=Some 47);
  let expected = [140,10;157,13;older] in
  let error = Failure "release failed" in
  let release = ref [] in
  O.Mem.callback := (fun address length ->
    release := (address,length) :: !release;
    require "release sees committed split, aliases intact"
      (p.process_state.P.proc_maps=expected &&
       p.process_state.P.proc_fds==fd && p.process_state.P.proc_sigact==sigact);
    raise error);
  require "remove propagates the original release fault"
    (try remove p 150 7; false with caught -> caught==error);
  require "fault leaves exactly one release call and committed split"
    (!release=[150,7] && p.process_state.P.proc_maps=expected && lookup_live 150=None);
  let prove_translated addr =
    try ignore (page_live addr); false with caught -> caught==O.page_fault
  in
  require "unowned high page uses the exact original fault" (prove_translated 4119);
  let cached = Hashtbl.create 4 in
  Hashtbl.replace cached 4096 1120;
  let high = {high_state=Kernel_memory.space_initial 4096 8192 cached} in
  p.process_state <- P.with_hvm (P.with_space p.process_state 17) (Some high);
  require "partial high page callback reads new process owner" (page_live 4119=1120);
  Hashtbl.replace cached 4096 1130;
  require "page callback keeps actual cache alias" (page_live 4119=1130);
  O.Mem.callback := (fun _ _ -> ())

let () =
  check_shared O.shared_ranges O.shared_lookup O.sysio_mirror_effects O.shared_mirror_write;
  check_shared ranges lookup mirror_effects mirror;
  check_maps O.add_map O.remove_range O.map_len_at O.hvm_page;
  check_maps add_map remove_range map_len_at page;
  print_endline "PASS: real shared lookup/mirror and process map providers preserve live aliases, partial application and exact faults."
