(* Primitive interpreter shared by the production kernel and fault-injection
   regressions. All signal/frame decisions belong to kernel_signal.soma. *)
module Make (Memory : sig
  val get : int -> int -> int
  val set : int -> int -> int -> unit
  val get_u32 : int -> int
  val get_u64 : int -> int
  val memset : int -> int -> int -> unit
  val set_u32 : int -> int -> unit
  val set_u64 : int -> int -> unit
  val memmove : int -> int -> int -> unit
end) = struct
  type state = {
    context : int;
    lookup : int -> string option;
    set_mask : int -> unit;
    reset : int -> unit;
    set_pending : int list -> unit;
    exit : int -> unit;
  }
  let rec perform state = function
    | Kernel_signal.Signal_done value -> value
    | Kernel_signal.Signal_lookup (number, continue) -> perform state (continue (state.lookup number))
    | Kernel_signal.Signal_decode (bytes, offset, continue) ->
        perform state (continue (Int64.to_int (String.get_int64_le bytes offset)))
    | Kernel_signal.Signal_get (register, continue) -> perform state (continue (Memory.get state.context register))
    | Kernel_signal.Signal_set (register, value, continue) -> Memory.set state.context register value; perform state continue
    | Kernel_signal.Signal_read32 (address, continue) -> perform state (continue (Memory.get_u32 address))
    | Kernel_signal.Signal_read64 (address, continue) -> perform state (continue (Memory.get_u64 address))
    | Kernel_signal.Signal_zero (address, size, continue) -> Memory.memset address 0 size; perform state continue
    | Kernel_signal.Signal_store32 (address, value, continue) -> Memory.set_u32 address value; perform state continue
    | Kernel_signal.Signal_store64 (address, value, continue) -> Memory.set_u64 address value; perform state continue
    | Kernel_signal.Signal_copy (destination, source, size, continue) -> Memory.memmove destination source size; perform state continue
    | Kernel_signal.Signal_mask (value, continue) -> state.set_mask value; perform state continue
    | Kernel_signal.Signal_reset (number, continue) -> state.reset number; perform state continue
    | Kernel_signal.Signal_pending (numbers, continue) -> state.set_pending numbers; perform state continue
    | Kernel_signal.Signal_exit (status, continue) -> state.exit status; perform state continue
end
