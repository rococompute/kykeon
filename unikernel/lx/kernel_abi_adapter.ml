(* Interpret the checked ABI requests against a guest-memory implementation.
   The same adapter is used with instrumented memory in host regressions. *)
module Make (Memory : sig
  val memset : int -> int -> int -> unit
  val set_u16 : int -> int -> unit
  val set_u32 : int -> int -> unit
  val set_u64 : int -> int -> unit
  val poke : int -> string -> unit
  val get_u64 : int -> int
end) = struct
  let writes timestamp operations =
    List.iter (function
      | Kernel_abi.Abi_zero (address, size) -> Memory.memset address 0 size
      | Kernel_abi.Abi_u16 (address, value) -> Memory.set_u16 address value
      | Kernel_abi.Abi_u32 (address, value) -> Memory.set_u32 address value
      | Kernel_abi.Abi_u64 (address, value) -> Memory.set_u64 address value
      | Kernel_abi.Abi_bytes (address, value) -> Memory.poke address value
      | Kernel_abi.Abi_timestamp addresses ->
          let value = timestamp () in List.iter (fun address -> Memory.set_u64 address value) addresses) operations

  let timespec address =
    let rec perform = function
      | Kernel_abi.Timespec_done value -> value
      | Kernel_abi.Timespec_load (address, continue) -> perform (continue (Memory.get_u64 address))
    in perform (Kernel_abi.read_timespec address)
end
