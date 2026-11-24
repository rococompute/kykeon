(* Narrow platform fixture for the real generated outer logging unit. *)
let events = ref []

let note event = events := event :: !events

module Mem = struct
  let lo = 0x200000
  let hi = ref 0x800000

  let total_free () =
    note "free";
    hi := 0xa00000;
    0x600000
end

module Kernel = struct
  let syscalls = ref 7

  let mono_ns () =
    note "clock";
    4_500_000_000
end

module Boot_arguments = Boot_arguments
module Boot_network = Boot_network
module Net = Net
