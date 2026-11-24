let syscall th nr : int Lwt.t =
  let p = th.proc in
  let a i = reg th i in
  let path_arg i =
    Kernel_envelope.path_arg {
      path_arg_read=a;cstring=Guest.cstring;trace=(fun () -> !trace);
      info=(fun s -> Log.info (fun m -> m "[%d/%d] sys %d path %S" (p).process_state.Process.proc_pid th.tid nr s));
      expand=(fun s -> filesystem_perform (Filesystem.expand_path filesystem_native p s (fun value -> Filesystem.Fs_done value)));
    } i
  in
  let filesystem action = Filesystem.native_syscall {filesystem_effects with arg=a; path_arg} action in
  let events action = Events.native_perform (events_effects ~arg:a ()) action in
  let event_wait action = Events.native_syscall (events_effects ~arg:a ~wait:(fun deadline condition -> wait_until ~deadline th condition) ()) action in
  let signal_calls action = Signal_calls_runtime.perform (signal_call_effects a) action in
  match Dispatch.classify Guest.high_base a nr with
  | Dispatch.Sys_return value -> ret value
  | Dispatch.Sys_openat -> filesystem (Filesystem.sys_openat filesystem_native p)
  | Dispatch.Sys_close -> ret (close_fd p (a 0))
  | Dispatch.Sys_read -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_read p)
  | Dispatch.Sys_write -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_write p)
  | Dispatch.Sys_vector_io write_mode -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_vector p write_mode)
  | Dispatch.Sys_positional_io read_mode -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_positional p read_mode)
  | Dispatch.Sys_seek -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.seek)
  | Dispatch.Sys_getdents -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_getdents p)
  | Dispatch.Sys_stat_at legacy_stat -> filesystem (Filesystem.sys_stat_at filesystem_native p legacy_stat)
  | Dispatch.Sys_stat -> filesystem (Filesystem.sys_stat filesystem_native p)
  | Dispatch.Sys_access_at -> filesystem (Filesystem.sys_access filesystem_native p)
  | Dispatch.Sys_readlink_at -> filesystem (Filesystem.sys_readlink filesystem_native p)
  | Dispatch.Sys_getcwd -> filesystem (Filesystem.sys_getcwd filesystem_native p)
  | Dispatch.Sys_chdir -> filesystem (Filesystem.sys_chdir p)
  | Dispatch.Sys_fchdir -> filesystem (Filesystem.sys_fchdir p)
  | Dispatch.Sys_mkdir_at -> filesystem (Filesystem.sys_mkdir p)
  | Dispatch.Sys_unlink_at -> filesystem (Filesystem.sys_unlink p)
  | Dispatch.Sys_rename_at -> filesystem (Filesystem.sys_rename p)
  | Dispatch.Sys_symlink_at -> filesystem (Filesystem.sys_symlink p)
  | Dispatch.Sys_link_at -> filesystem (Filesystem.sys_link p)
  | Dispatch.Sys_truncate -> filesystem (Filesystem.sys_truncate p)
  | Dispatch.Sys_statfs -> filesystem (Filesystem.sys_statfs ())
  | Dispatch.Sys_dup -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.duplicate)
  | Dispatch.Sys_dup3 -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.duplicate_to)
  | Dispatch.Sys_fcntl -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) (Descriptor.control pipe_cap))
  | Dispatch.Sys_pipe -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_pipe p)
  | Dispatch.Sys_ioctl -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) (Descriptor.ioctl ()))
  | Dispatch.Sys_eventfd -> ret (events (Events.sys_eventfd p))
  | Dispatch.Sys_timer_create -> ret (events (Events.sys_timer_create p))
  | Dispatch.Sys_timer_set -> ret (events (Events.sys_timer_set p))
  | Dispatch.Sys_timer_get -> ret (events (Events.sys_timer_get ()))
  | Dispatch.Sys_memfd -> filesystem (Filesystem.sys_memfd p)
  | Dispatch.Sys_epoll_create -> ret (events (Events.sys_epoll_create p))
  | Dispatch.Sys_epoll_ctl -> ret (events (Events.sys_epoll_ctl p))
  | Dispatch.Sys_epoll_wait legacy_wait -> event_wait (Events.sys_epoll_wait p legacy_wait)
  | Dispatch.Sys_ppoll -> event_wait (Events.sys_ppoll p)
  | Dispatch.Sys_pselect -> event_wait (Events.sys_pselect ())
  (* --- memory --- *)
  | Dispatch.Sys_brk -> Mapping_runtime.perform (mapping_effects p) (Mapping.brk (mapping_state p) (a 0))
  | Dispatch.Sys_mmap ->
      Mapping_runtime.perform (mapping_effects p)
        (Mapping.mmap Guest.high_base Guest.high_top (a 0) (a 1) (a 2) (a 3) (s32 (a 4)) (a 5))
  | Dispatch.Sys_high_munmap ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.high_munmap (mapping_state p) (a 0) (a 1))
  | Dispatch.Sys_high_madvise ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.high_madvise (mapping_state p) (a 0) (a 1) (a 2))
  | Dispatch.Sys_munmap ->
      Kernel_small.native_unmap
        (fun () -> Kernel_small.native_flatten List.rev_append (fun step initial -> Hashtbl.fold step shared_maps initial) shared_ranges)
        a Mapping.munmap (fun () -> mapping_effects p) Mapping_runtime.perform
  | Dispatch.Sys_mremap ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.mremap (mapping_state p) (a 0) (a 1) (a 2) (a 3))
  | Dispatch.Sys_dontneed ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.dontneed (mapping_state p) (a 0) (a 1))
  | Dispatch.Sys_close_range -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.close_range)
  | Dispatch.Sys_flock -> ret (Kernel_small.flock a (get_fd p) ebadf)
  | Dispatch.Sys_sync_cache -> Guest.sync_icache (); ret 0
  | Dispatch.Sys_clone -> do_clone th (a 0) (a 1) (a 2) (a 3) (a 4)
  | Dispatch.Sys_execve -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_execve th p
  | Dispatch.Sys_exit -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_exit th p
  | Dispatch.Sys_exit_group -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_exit_group th p
  | Dispatch.Sys_wait4 -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_wait4 th p
  | Dispatch.Sys_set_tid_address -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_set_tid th p
  | Dispatch.Sys_getpid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getpid th p
  | Dispatch.Sys_getppid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getppid th p
  | Dispatch.Sys_gettid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_gettid th p
  | Dispatch.Sys_getresid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getresid th p
  | Dispatch.Sys_getgroups -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getgroups th p
  | Dispatch.Sys_setpgid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_setpgid th p
  | Dispatch.Sys_getpgid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getpgid th p
  | Dispatch.Sys_setsid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_setsid th p
  | Dispatch.Sys_umask -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_umask th p
  | Dispatch.Sys_prctl -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_prctl th p
  | Dispatch.Sys_signal (is_tgkill, is_kill) -> signal_calls (Signal_calls.sys_signal p is_tgkill is_kill)
  | Dispatch.Sys_sigaction -> signal_calls (Signal_calls.sys_sigaction p)
  | Dispatch.Sys_invalid_sigprocmask -> signal_calls (Signal_calls.sys_invalid_sigprocmask Guest.high_base)
  | Dispatch.Sys_sigprocmask -> signal_calls (Signal_calls.sys_sigprocmask th)
  | Dispatch.Sys_sigaltstack -> signal_calls (Signal_calls.sys_sigaltstack th)
  | Dispatch.Sys_sigsuspend -> signal_calls (Signal_calls.sys_sigsuspend th)
  | Dispatch.Sys_sigpending -> signal_calls (Signal_calls.sys_sigpending ())
  | Dispatch.Sys_sigtimedwait -> signal_calls (Signal_calls.sys_sigtimedwait ())
  | Dispatch.Sys_sigreturn -> signal_calls (Signal_calls.sys_sigreturn th)
  (* --- time --- *)
  | Dispatch.Sys_clock_gettime -> Kernel_system.run (system_effects th a) (Kernel_system.clock_gettime ())
  | Dispatch.Sys_clock_getres -> Kernel_system.run (system_effects th a) (Kernel_system.clock_getres ())
  | Dispatch.Sys_gettimeofday -> Kernel_system.run (system_effects th a) (Kernel_system.gettimeofday ())
  | Dispatch.Sys_nanosleep -> Kernel_system.run (system_effects th a) (Kernel_system.nanosleep ())
  | Dispatch.Sys_clock_nanosleep -> Kernel_system.run (system_effects th a) (Kernel_system.clock_nanosleep ())
  | Dispatch.Sys_yield -> Kernel_system.run (system_effects th a) (Kernel_system.yield ())
  | Dispatch.Sys_affinity -> Kernel_system.run (system_effects th a) (Kernel_system.affinity ())
  | Dispatch.Sys_futex -> Kernel_wait.futex (futex_effects a) th
  (* --- system info --- *)
  | Dispatch.Sys_uname -> Kernel_system.run (system_effects th a) (Kernel_system.uname ())
  | Dispatch.Sys_getlimit legacy_limit -> Kernel_system.run (system_effects th a) (Kernel_system.getlimit legacy_limit)
  | Dispatch.Sys_getusage -> Kernel_system.run (system_effects th a) (Kernel_system.getusage ())
  | Dispatch.Sys_times -> Kernel_system.run (system_effects th a) (Kernel_system.times ())
  | Dispatch.Sys_sysinfo -> Kernel_system.run (system_effects th a) (Kernel_system.sysinfo ())
  | Dispatch.Sys_getrandom -> Kernel_system.run (system_effects th a) (Kernel_system.getrandom ())
  (* --- sockets: only AF_UNIX socketpair so far; see DESIGN.md --- *)
  | Dispatch.Sys_socketpair -> Network_runtime.perform (network_effects th a) (Network.sys_socketpair p)
  | Dispatch.Sys_socket -> Network_runtime.perform (network_effects th a) (Network.sys_socket p)
  | Dispatch.Sys_connect -> Network_runtime.perform (network_effects th a) (Network.sys_connect p)
  | Dispatch.Sys_bind -> Network_runtime.perform (network_effects th a) (Network.sys_bind p)
  | Dispatch.Sys_sockname local_name -> Network_runtime.perform (network_effects th a) (Network.sys_sockname p local_name)
  | Dispatch.Sys_getsockopt ->
      let effects = {
        Kernel_envelope.arg=a;lookup=get_fd p;
        inspect=(fun descriptor ~pair ~internet ~other -> match descriptor.obj.k with
          | Sockpair s -> pair s.creator_pid | Sock socket -> internet socket | _ -> other ());
        error=(fun socket -> socket.serr);kind=(fun socket -> socket.stype);
        pair=(fun creator -> Socket.Socket_pair creator);internet_view=(fun kind error -> Socket.Socket_internet (kind,error));
        missing=(fun () -> Socket.Socket_missing);other_view=(fun () -> Socket.Socket_other);
        noop=(function Kernel_envelope.Noop_missing -> (fun () -> ())
          | Kernel_envelope.Noop_other -> (fun () -> ()) | Kernel_envelope.Noop_pair -> (fun () -> ()));
        clear=(fun socket -> fun () -> socket.serr <- 0);
        perform=(fun view clear_error level option data length -> Socket_memory.perform ~clear_error (Socket.get_option view level option data length));
      } in
      ret (Kernel_envelope.getsockopt_with effects)
  | Dispatch.Sys_sendto -> Network_runtime.perform (network_effects th a) (Network.sys_sendto network_native p)
  | Dispatch.Sys_recvfrom -> Network_runtime.perform (network_effects th a) (Network.sys_recvfrom p)
  | Dispatch.Sys_message_io send_mode -> Network_runtime.perform (network_effects th a) (Network.sys_message_io p send_mode)
  | Dispatch.Sys_unknown ->
      ret (Kernel_envelope.unimplemented {
        mem=(fun () -> Hashtbl.mem nsys nr);replace=(fun () -> Hashtbl.replace nsys nr ());
        warn=(fun () -> Log.warn (fun m -> m "[%d] unimplemented syscall %d" (p).process_state.Process.proc_pid nr));
      } enosys)

