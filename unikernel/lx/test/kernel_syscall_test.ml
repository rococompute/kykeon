module D = Kernel_syscall
let describe = function
  | D.Sys_access_at -> ("access_at", [])
  | D.Sys_affinity -> ("affinity", [])
  | D.Sys_bind -> ("bind", [])
  | D.Sys_brk -> ("brk", [])
  | D.Sys_chdir -> ("chdir", [])
  | D.Sys_clock_getres -> ("clock_getres", [])
  | D.Sys_clock_gettime -> ("clock_gettime", [])
  | D.Sys_clock_nanosleep -> ("clock_nanosleep", [])
  | D.Sys_clone -> ("clone", [])
  | D.Sys_close -> ("close", [])
  | D.Sys_close_range -> ("close_range", [])
  | D.Sys_connect -> ("connect", [])
  | D.Sys_dontneed -> ("dontneed", [])
  | D.Sys_dup -> ("dup", [])
  | D.Sys_dup3 -> ("dup3", [])
  | D.Sys_epoll_create -> ("epoll_create", [])
  | D.Sys_epoll_ctl -> ("epoll_ctl", [])
  | D.Sys_epoll_wait legacy_wait -> ("epoll_wait", [(if legacy_wait then 1 else 0)])
  | D.Sys_eventfd -> ("eventfd", [])
  | D.Sys_execve -> ("execve", [])
  | D.Sys_exit -> ("exit", [])
  | D.Sys_exit_group -> ("exit_group", [])
  | D.Sys_fchdir -> ("fchdir", [])
  | D.Sys_fcntl -> ("fcntl", [])
  | D.Sys_flock -> ("flock", [])
  | D.Sys_futex -> ("futex", [])
  | D.Sys_getcwd -> ("getcwd", [])
  | D.Sys_getdents -> ("getdents", [])
  | D.Sys_getgroups -> ("getgroups", [])
  | D.Sys_getlimit legacy_limit -> ("getlimit", [(if legacy_limit then 1 else 0)])
  | D.Sys_getpgid -> ("getpgid", [])
  | D.Sys_getpid -> ("getpid", [])
  | D.Sys_getppid -> ("getppid", [])
  | D.Sys_getrandom -> ("getrandom", [])
  | D.Sys_getresid -> ("getresid", [])
  | D.Sys_getsockopt -> ("getsockopt", [])
  | D.Sys_gettid -> ("gettid", [])
  | D.Sys_gettimeofday -> ("gettimeofday", [])
  | D.Sys_getusage -> ("getusage", [])
  | D.Sys_high_madvise -> ("high_madvise", [])
  | D.Sys_high_munmap -> ("high_munmap", [])
  | D.Sys_invalid_sigprocmask -> ("invalid_sigprocmask", [])
  | D.Sys_ioctl -> ("ioctl", [])
  | D.Sys_link_at -> ("link_at", [])
  | D.Sys_memfd -> ("memfd", [])
  | D.Sys_message_io send_mode -> ("message_io", [(if send_mode then 1 else 0)])
  | D.Sys_mkdir_at -> ("mkdir_at", [])
  | D.Sys_mmap -> ("mmap", [])
  | D.Sys_mremap -> ("mremap", [])
  | D.Sys_munmap -> ("munmap", [])
  | D.Sys_nanosleep -> ("nanosleep", [])
  | D.Sys_openat -> ("openat", [])
  | D.Sys_pipe -> ("pipe", [])
  | D.Sys_positional_io read_mode -> ("positional_io", [(if read_mode then 1 else 0)])
  | D.Sys_ppoll -> ("ppoll", [])
  | D.Sys_prctl -> ("prctl", [])
  | D.Sys_pselect -> ("pselect", [])
  | D.Sys_read -> ("read", [])
  | D.Sys_readlink_at -> ("readlink_at", [])
  | D.Sys_recvfrom -> ("recvfrom", [])
  | D.Sys_rename_at -> ("rename_at", [])
  | D.Sys_return value -> ("return", [value])
  | D.Sys_seek -> ("seek", [])
  | D.Sys_sendto -> ("sendto", [])
  | D.Sys_set_tid_address -> ("set_tid_address", [])
  | D.Sys_setpgid -> ("setpgid", [])
  | D.Sys_setsid -> ("setsid", [])
  | D.Sys_sigaction -> ("sigaction", [])
  | D.Sys_sigaltstack -> ("sigaltstack", [])
  | D.Sys_signal (is_tgkill, is_kill) -> ("signal", [(if is_tgkill then 1 else 0); (if is_kill then 1 else 0)])
  | D.Sys_sigpending -> ("sigpending", [])
  | D.Sys_sigprocmask -> ("sigprocmask", [])
  | D.Sys_sigreturn -> ("sigreturn", [])
  | D.Sys_sigsuspend -> ("sigsuspend", [])
  | D.Sys_sigtimedwait -> ("sigtimedwait", [])
  | D.Sys_socket -> ("socket", [])
  | D.Sys_socketpair -> ("socketpair", [])
  | D.Sys_sockname local_name -> ("sockname", [(if local_name then 1 else 0)])
  | D.Sys_stat -> ("stat", [])
  | D.Sys_stat_at legacy_stat -> ("stat_at", [(if legacy_stat then 1 else 0)])
  | D.Sys_statfs -> ("statfs", [])
  | D.Sys_symlink_at -> ("symlink_at", [])
  | D.Sys_sync_cache -> ("sync_cache", [])
  | D.Sys_sysinfo -> ("sysinfo", [])
  | D.Sys_timer_create -> ("timer_create", [])
  | D.Sys_timer_get -> ("timer_get", [])
  | D.Sys_timer_set -> ("timer_set", [])
  | D.Sys_times -> ("times", [])
  | D.Sys_truncate -> ("truncate", [])
  | D.Sys_umask -> ("umask", [])
  | D.Sys_uname -> ("uname", [])
  | D.Sys_unknown -> ("unknown", [])
  | D.Sys_unlink_at -> ("unlink_at", [])
  | D.Sys_vector_io write_mode -> ("vector_io", [(if write_mode then 1 else 0)])
  | D.Sys_wait4 -> ("wait4", [])
  | D.Sys_write -> ("write", [])
  | D.Sys_yield -> ("yield", [])

module R = Ocaml_syscall_reference
let checked = ref 0
let check high_base number address advice =
  let capture classify =
    let reads = ref [] in
    let args index = reads := index :: !reads;
      match index with 0 -> address | 2 -> advice | _ -> failwith "unexpected classification register" in
    let result = classify high_base args number in result, List.rev !reads
  in
  let expected = capture R.classify in
  let actual = capture (fun high args number -> describe (D.classify high args number)) in
  if expected <> actual then failwith (Printf.sprintf "syscall selection/effects differ: nr=%d address=%d advice=%d base=%d" number address advice high_base);
  incr checked
let () =
  let high = 0x2_0000_0000 in
  let args = [0,0; 0,4; 1,4; 2,0; 3,0; high-1,4; high,0; high,4; high+4096,99;
    -1,4; min_int,4; max_int,4; 0,5] in
  List.iter (fun base ->
    for number = -64 to 1024 do List.iter (fun (a,b) -> check base number a b) args done)
    [min_int; 0; 1; high; max_int];
  let rng = Random.State.make [|0x53595343; 0x534f4d41|] in
  let random_word () = Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60) in
  for _ = 1 to 20000 do
    let number = if Random.State.bool rng then Random.State.int rng 512 else random_word () in
    check high number (random_word ()) (random_word ())
  done;
  Printf.printf "PASS: %d syscall selections, alias modes, compatibility returns and ordered argument reads match OCaml.\n" !checked
