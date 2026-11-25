open Kernel_proc_layout.Layout
module Process = Kernel_process
module Policy = Kernel_policy
module Memory = Kernel_memory
module Memory_runtime = Kernel_memory
let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 8

module Mem = struct
  let callback = ref (fun (_ : int) (_ : int) -> ())
  let release address length = !callback address length
end

let page_fault = Failure "test high page fault"
let memory_effects =
  Kernel_memory_provider.operations (fun _ _ -> assert false) (fun () -> assert false)
    page_fault (fun _ _ _ -> assert false) (fun _ _ _ -> assert false)
    (fun _ _ _ -> assert false) (fun _ _ -> assert false)
