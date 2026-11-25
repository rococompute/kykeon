(* Unchanged memory-root region from 694bfbd, with host-only primitive modules.
   Full earlier memory/high-memory policies have separate original references. *)
open Kernel_proc_layout.Layout
module Memory = Kernel_memory
module Memory_runtime = Kernel_memory
module Process = Kernel_process
