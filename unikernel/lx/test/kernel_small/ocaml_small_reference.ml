(* Frozen original six regions at 3e3353a. *)
open Small_fixture
let sleep_ns n = Mirage_sleep.ns (Int64.of_int (max 0 n))

let shared_ranges ino =
  List.map (fun (offset, size, address) -> ((offset, size), address))
    (Option.value ~default:[] (Hashtbl.find_opt shared_maps ino))

let record_shared = (fun n offset length address ->
      Hashtbl.replace shared_maps n.Vfs.ino ((offset,length,address)::Option.value ~default:[] (Hashtbl.find_opt shared_maps n.Vfs.ino)))

let high_log p = (fun address stop -> if !trace then Log.info (fun m -> m "[%d] high reservation %#x-%#x" (p).process_state.Process.proc_pid address stop))

let unmap p a =
let shared = Hashtbl.fold (fun ino _ acc -> List.rev_append (shared_ranges ino) acc) shared_maps [] in
      Mapping_runtime.perform (mapping_effects p) (Mapping.munmap shared (a 0) (a 1))

let flock p a = ret (if get_fd p (a 0) = None then -ebadf else 0)
