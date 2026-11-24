open Kernel_proc_layout.Layout
module P = Kernel_process

let () =
 let fields = Kernel_process_access.fields in
 let fds = Hashtbl.create 2 and signals = Hashtbl.create 2 in
 let owner = { process_state = P.initial (-17) None fds signals } in
 let prior = owner.process_state in
 let descriptor : Kernel_objects.Layout.fd = {
   obj={ k=Null; fl=2; pos=0; refs=1; opath="" };
   cloexec=false
 } in
 assert (fields.live_pid owner = -17 && fields.live_fd owner 3 = None);
 Hashtbl.add fds 3 descriptor;
 assert (match fields.live_fd owner 3 with Some actual -> actual == descriptor | None -> false);
 let path = Bytes.to_string (Bytes.of_string "/native-owner") in
 fields.live_set_cwd owner path;
 assert (fields.live_cwd owner == path && prior.proc_cwd <> path && owner.process_state.proc_fds == fds);
 let thread = {tid=11;proc=owner;ctx=9;clear_tid=0;alive=true;sigmask=0;altstack=(0,0,0);pending=[];interrupt=None} in
 let threads = [thread] in
 fields.live_set_threads owner threads;
 fields.live_set_space owner max_int;
 fields.live_set_status owner min_int;
 fields.live_mark_reaped owner;
 let maps = [(-2,4096);(4096,8192)] in
 fields.live_set_fmaps owner maps;
 assert (fields.live_threads owner == threads && owner.process_state.proc_space = max_int);
 assert (fields.live_status owner = Some min_int && owner.process_state.proc_reaped && owner.process_state.proc_fmaps == maps);
 let guest : Guest.space = {lo=4;hi=8;delta=0;page=Fun.id;cow_lo=0;cow_hi=0} in
 owner.process_state <- P.with_gspace owner.process_state (Some guest);
 owner.process_state <- P.with_owned_space owner.process_state (Some ((1,2),3));
 fields.live_clear_gspace owner;
 fields.live_clear_hvm owner;
 fields.live_clear_owned owner;
 assert (owner.process_state.proc_gspace = None && owner.process_state.proc_hvm = None &&
         owner.process_state.proc_owned_space = None);
 let original owner status = owner.process_state <- P.with_status owner.process_state (Some status) in
 let allocation set =
   Gc.full_major ();
   let before = Gc.allocated_bytes () in
   for value = 1 to 100_000 do set owner value done;
   assert (fields.live_status owner = Some 100_000);
   Gc.allocated_bytes () -. before in
 let old = allocation original and fresh = allocation fields.live_set_status in
 assert (fresh <= old +. 4096.);
 Printf.printf "PASS: live kernel process fields, physical aliases and state update allocation (%.0f/%.0f bytes).\n" old fresh
