(* Shared synchronous executor for demand-paging actions. State reads and
   storage operations are primitive boundaries; decisions belong to Soma. *)
module Make (Memory : sig
  exception Fault
  val raw_memset : int -> int -> int -> unit
  val raw_memmove : int -> int -> int -> unit
  val space_map : int -> int -> int -> bool
  val space_unmap : int -> int -> unit
end) = struct
  type 'h effects = {
    allocate : int -> int -> int option;
    snapshot : 'h -> Kernel_memory.high_state;
    current : 'h -> int -> unit;
    set_end : 'h -> int -> unit;
    spare : 'h -> int list -> unit;
    chunks : 'h -> (int * int) list -> unit;
    lookup : 'h -> int -> int option;
    parent_lookup : 'h -> int -> int option;
    store_page : 'h -> int -> int -> unit;
    remove_page : 'h -> int -> unit;
    count : 'h -> int;
    entries : 'h -> (int * int) list;
  }
  let rec perform e = function
    | Kernel_memory.Memory_done value -> value
    | Kernel_memory.Memory_fault -> raise Memory.Fault
    | Kernel_memory.Memory_allocate (alignment, length, next) -> perform e (next (e.allocate alignment length))
    | Kernel_memory.Memory_snapshot (high, next) -> perform e (next (e.snapshot high))
    | Kernel_memory.Memory_current (high, value, next) -> e.current high value; perform e next
    | Kernel_memory.Memory_end (high, value, next) -> e.set_end high value; perform e next
    | Kernel_memory.Memory_spare (high, values, next) -> e.spare high values; perform e next
    | Kernel_memory.Memory_chunks (high, values, next) -> e.chunks high values; perform e next
    | Kernel_memory.Memory_zero (address, length, next) -> Memory.raw_memset address 0 length; perform e next
    | Kernel_memory.Memory_copy (destination, source, length, next) -> Memory.raw_memmove destination source length; perform e next
    | Kernel_memory.Memory_lookup (high, page, next) -> perform e (next (e.lookup high page))
    | Kernel_memory.Memory_parent_lookup (high, page, next) -> perform e (next (e.parent_lookup high page))
    | Kernel_memory.Memory_store_page (high, page, frame, next) -> e.store_page high page frame; perform e next
    | Kernel_memory.Memory_remove_page (high, page, next) -> e.remove_page high page; perform e next
    | Kernel_memory.Memory_map (space, page, frame, next) -> perform e (next (Memory.space_map space page frame))
    | Kernel_memory.Memory_unmap (space, page, next) -> Memory.space_unmap space page; perform e next
    | Kernel_memory.Memory_count (high, next) -> perform e (next (e.count high))
    | Kernel_memory.Memory_entries (high, next) -> perform e (next (e.entries high))
    | Kernel_memory.Memory_scan (high, space, page, stop, next) -> perform e (Kernel_memory.scan_step high space page stop next)
    | Kernel_memory.Memory_drop_list (high, space, entries, next) -> perform e (Kernel_memory.drop_step high space entries next)
end
