(* Primitive interpreter shared with differential/fault-injection tests.
   Address layouts, option decisions and effect ordering live in Soma. *)
module Make (Memory : sig
  val get_u32 : int -> int
  val peek : int -> int -> string
  val memset : int -> int -> int -> unit
  val set_u16 : int -> int -> unit
  val set_u32 : int -> int -> unit
  val poke : int -> string -> unit
end) = struct
  let rec perform ?(parse=int_of_string_opt) ?(clear_error=fun () -> ()) = function
    | Kernel_socket.Socket_done value -> value
    | Kernel_socket.Socket_read32 (address, next) -> perform ~parse ~clear_error (next (Memory.get_u32 address))
    | Kernel_socket.Socket_peek (address, size, next) -> perform ~parse ~clear_error (next (Memory.peek address size))
    | Kernel_socket.Socket_zero (address, size, next) -> Memory.memset address 0 size; perform ~parse ~clear_error next
    | Kernel_socket.Socket_store16 (address, value, next) -> Memory.set_u16 address value; perform ~parse ~clear_error next
    | Kernel_socket.Socket_store32 (address, value, next) -> Memory.set_u32 address value; perform ~parse ~clear_error next
    | Kernel_socket.Socket_poke (address, bytes, next) -> Memory.poke address bytes; perform ~parse ~clear_error next
    | Kernel_socket.Socket_parse (text, next) -> perform ~parse ~clear_error (next (parse text))
    | Kernel_socket.Socket_clear_error next -> clear_error (); perform ~parse ~clear_error next
    | Kernel_socket.Socket_invalid message -> invalid_arg message
    | Kernel_socket.Socket_failure message -> failwith message
end
