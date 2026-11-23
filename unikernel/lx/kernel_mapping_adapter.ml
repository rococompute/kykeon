(* Shared executor for mapping requests. Storage, allocation and machine/VFS
   primitives are supplied by the runtime; Soma chooses and orders them. *)
open Lwt.Infix
module Make (Memory : sig
  val memmove : int -> int -> int -> unit
  val memset : int -> int -> int -> unit
  val sync_icache : unit -> unit
end) = struct
  type 'node effects = {
    is_free : int -> int -> bool;
    reserve : int -> int -> bool;
    allocate : int -> int option;
    file : int -> 'node option;
    shared_lookup : 'node -> int -> int -> int option;
    record_shared : 'node -> int -> int -> int -> unit;
    read_file : 'node -> int -> int -> int -> int Lwt.t;
    add : int -> int -> unit;
    remove : int -> int -> unit;
    file_add : int -> int -> unit;
    ensure_high : unit -> int * (int * int) list;
    high_release : int -> int -> unit;
    high_add : int -> int -> unit;
    high_remove : int -> int -> unit;
    high_next : int -> unit;
    high_log : int -> int -> unit;
    set_break : int -> unit;
    set_break_upper : int -> unit;
  }
  let rec perform e = function
    | Kernel_mapping.Mapping_done value -> Lwt.return value
    | Kernel_mapping.Mapping_is_free (address, length, next) -> perform e (next (e.is_free address length))
    | Kernel_mapping.Mapping_reserve (address, length, next) -> perform e (next (e.reserve address length))
    | Kernel_mapping.Mapping_allocate (length, next) -> perform e (next (e.allocate length))
    | Kernel_mapping.Mapping_file (fd, next) -> perform e (next (e.file fd))
    | Kernel_mapping.Mapping_shared_lookup (node, offset, length, next) -> perform e (next (e.shared_lookup node offset length))
    | Kernel_mapping.Mapping_record_shared (node, offset, length, address, next) -> e.record_shared node offset length address; perform e next
    | Kernel_mapping.Mapping_read_file (node, offset, address, length, next) -> e.read_file node offset address length >>= fun result -> perform e (next result)
    | Kernel_mapping.Mapping_sync next -> Memory.sync_icache (); perform e next
    | Kernel_mapping.Mapping_add (address, length, next) -> e.add address length; perform e next
    | Kernel_mapping.Mapping_remove (address, length, next) -> e.remove address length; perform e next
    | Kernel_mapping.Mapping_file_add (address, length, next) -> e.file_add address length; perform e next
    | Kernel_mapping.Mapping_move (destination, source, length, next) -> Memory.memmove destination source length; perform e next
    | Kernel_mapping.Mapping_zeroes pieces -> List.iter (fun (address,length) -> Memory.memset address 0 length) pieces; Lwt.return 0
    | Kernel_mapping.Mapping_ensure_high next -> perform e (next (e.ensure_high ()))
    | Kernel_mapping.Mapping_high_release (address, length, next) -> e.high_release address length; perform e next
    | Kernel_mapping.Mapping_high_add (address, length, next) -> e.high_add address length; perform e next
    | Kernel_mapping.Mapping_high_remove (address, length, next) -> e.high_remove address length; perform e next
    | Kernel_mapping.Mapping_high_next (address, next) -> e.high_next address; perform e next
    | Kernel_mapping.Mapping_high_log (address, stop, next) -> e.high_log address stop; perform e next
    | Kernel_mapping.Mapping_break (value, next) -> e.set_break value; perform e next
    | Kernel_mapping.Mapping_break_upper (value, next) -> e.set_break_upper value; perform e next
end
