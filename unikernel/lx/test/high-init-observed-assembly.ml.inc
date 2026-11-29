let high_init_effects =
  Kernel_high_init.build_live_operations
    (fun owner -> owner.process_state)
    (fun owner state -> owner.process_state <- state)
    (fun state -> state.Process.proc_pid)
    (fun state -> state.Process.proc_space)
    (fun state -> state.Process.proc_hvm)
    (fun state -> state.Process.proc_gspace)
    Process.with_space Process.with_owned_space Process.with_hvm Process.with_gspace
    Memory.space_initial Memory.space_fork (fun high -> high.high_state)
    (fun high_state -> { high_state })
    (fun lo hi delta page cow_lo cow_hi -> { Guest.lo; hi; delta; page; cow_lo; cow_hi })
    (fun window -> ((window.Guest.lo,window.Guest.hi),window.Guest.delta))
    Guest.high_base Mem.lo (fun () -> !Mem.hi)
    Guest.space_new Guest.space_new_ro Hashtbl.create hvm_page Guest.Fault
    (fun length -> Mem.alloc ~align:4096 length) Guest.raw_memmove Mem.release
