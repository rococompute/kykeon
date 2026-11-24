(* Shared interpreter: loop transitions and all packing/traversal decisions
   are Soma; the runtime supplies guest memory and object primitives. *)
open Lwt.Infix
module Make (Memory : sig
  val get_u64 : int -> int
  val peek : int -> int -> string
  val memset : int -> int -> int -> unit
  val set_u64 : int -> int -> unit
  val set_u16 : int -> int -> unit
  val poke : int -> string -> unit
end) = struct
  type effects = {
    read : int -> int -> int Lwt.t;
    write : string -> int Lwt.t;
    entry : int -> string * int * int;
    set_position : int -> unit;
  }
  let perform effects initial =
    let buffer = ref None in
    let get_buffer () = match !buffer with Some b -> b | None -> assert false in
    let rec run = function
      | Kernel_vector.Vector_done value -> Lwt.return value
      | Kernel_vector.Vector_continue state -> run (Kernel_vector.vector_step String.length state)
      | Kernel_vector.Vector_read64 (address, next) -> run (next (Memory.get_u64 address))
      | Kernel_vector.Vector_peek (address, length, next) -> run (next (Memory.peek address length))
      | Kernel_vector.Vector_read_into (address, length, next) -> effects.read address length >>= fun result -> run (next result)
      | Kernel_vector.Vector_write (data, next) -> effects.write data >>= fun result -> run (next result)
      | Kernel_vector.Vector_buffer_create next -> buffer := Some (Buffer.create 256); run next
      | Kernel_vector.Vector_buffer_add (data, next) -> Buffer.add_string (get_buffer ()) data; run next
      | Kernel_vector.Vector_buffer_contents next -> run (next (Buffer.contents (get_buffer ())))
      | Kernel_vector.Vector_entry (position, next) -> let name,inode,dtype = effects.entry position in run (next ((name,inode),dtype))
      | Kernel_vector.Vector_set_position (position, next) -> effects.set_position position; run next
      | Kernel_vector.Vector_zero (address, length, next) -> Memory.memset address 0 length; run next
      | Kernel_vector.Vector_store64 (address, value, next) -> Memory.set_u64 address value; run next
      | Kernel_vector.Vector_store16 (address, value, next) -> Memory.set_u16 address value; run next
      | Kernel_vector.Vector_char (address, value, next) -> Memory.poke address (String.make 1 (Char.chr value)); run next
      | Kernel_vector.Vector_bytes (address, data, next) -> Memory.poke address data; run next
    in run initial
end
