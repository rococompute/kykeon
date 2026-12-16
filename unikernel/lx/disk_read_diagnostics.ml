(* A read can fail synchronously (allocating its destination) or later while
   copying sectors. Keep the archived path lookup off the successful path. *)
module Make (Disk : sig type t end) = struct
  let root : (Disk.t * (int -> int -> string option)) option ref = ref None
  let register disk resolve = root := Some (disk, resolve)

  let report disk offset bytes =
    Printf.eprintf "disk read out of memory: offset=%d requested_bytes=%d\n%!" offset bytes;
    let heap = Gc.stat () in
    let path = match !root with
      | Some (owner, resolve) when owner == disk ->
          Option.value ~default:"<unmapped>" (resolve offset bytes)
      | _ -> "<unmapped>" in
    let word_bytes = Sys.word_size / 8 in
    Printf.eprintf
      "disk read details: path=%S heap_bytes=%d free_heap_bytes=%d\n%!"
      path (heap.heap_words * word_bytes) (heap.free_words * word_bytes)

  let read f disk offset bytes =
    let on_error = function
      | Out_of_memory -> (try report disk offset bytes with _ -> ())
      | _ -> () in
    match f disk offset bytes with
    | promise -> Lwt.on_failure promise on_error; promise
    | exception Out_of_memory ->
        let trace = Printexc.get_raw_backtrace () in
        on_error Out_of_memory;
        Printexc.raise_with_backtrace Out_of_memory trace
end
