(* Native observers for running the byte-exact pre-port syscall source. *)
type action = string * int list

type routes =
  (int, int, int Lwt.t, action, action, action, action, action, action, action,
   action, action, action, int) Kernel_syscall_dispatch.routes

module Make (Test : sig
  val ops : routes
  val high : int
  val top : int
  val number : int
  val thread : int
  val process : int
end) = struct
  module Dispatch = Kernel_syscall
  module Process = struct type state = {proc_pid : int} end
  type process = {process_state : Process.state}
  type thread = {proc : process; tid : int}
  type socket = {stype : int; mutable serr : int}
  type pair = {creator_pid : int}
  type kind = Sockpair of pair | Sock of socket | Other
  type obj = {k : kind}
  type descriptor = {obj : obj}

  module Guest = struct
    let high_base = Test.high
    let high_top = Test.top
    let cstring _ = assert false
    let sync_icache () = ignore (Test.ops.flush_cache (fun () -> Lwt.return 0))
  end

  module Log = struct
    let info message = message (Printf.ksprintf ignore)
    let warn message = message (Printf.ksprintf ignore)
  end

  let trace = ref false
  let nsys = Hashtbl.create 4
  let enosys = -38
  let ebadf = -9
  let pipe_cap = 4096
  let filesystem_native = ()
  let network_native = ()
  let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 4
  let shared_ranges _ = []
  let reg th index = Test.ops.read_register th.tid index
  let ret = Test.ops.result
  let close_fd p = Test.ops.close p.process_state.Process.proc_pid
  let sysio_effects th arg = th.tid, arg
  let fd_effects ~arg p = p.process_state.Process.proc_pid, arg
  let events_effects ~arg ?wait:_ () = arg
  let signal_call_effects arg = arg
  let system_effects th arg = th.tid, arg
  let network_effects th arg = th.tid, arg
  let mapping_effects p = p.process_state.Process.proc_pid
  let mapping_state p = Test.ops.map_state p.process_state.Process.proc_pid
  let process_call_effects ~arg ~path = arg, path
  let futex_effects arg = arg
  let wait_until ~deadline:_ _ _ = assert false
  let do_clone th = Test.ops.clone th.tid
  let s32 = Test.ops.signed32
  let get_fd _ _ = None

  module Filesystem = struct
    type effects = {arg : int -> int; path_arg : int -> string; extra : unit}
    type path = Fs_done of string
    let expand_path _ _ text k = k text
    let native_syscall effects action = Test.ops.file_run effects.arg effects.path_arg action
    let sys_openat _ p = Test.ops.plan_openat p.process_state.Process.proc_pid
    let sys_stat_at _ p flag1 = Test.ops.plan_stat_at p.process_state.Process.proc_pid flag1
    let sys_stat _ p = Test.ops.plan_stat p.process_state.Process.proc_pid
    let sys_access _ p = Test.ops.plan_access_at p.process_state.Process.proc_pid
    let sys_readlink _ p = Test.ops.plan_readlink_at p.process_state.Process.proc_pid
    let sys_getcwd _ p = Test.ops.plan_getcwd p.process_state.Process.proc_pid
    let sys_chdir p = Test.ops.plan_chdir p.process_state.Process.proc_pid
    let sys_fchdir p = Test.ops.plan_fchdir p.process_state.Process.proc_pid
    let sys_mkdir p = Test.ops.plan_mkdir_at p.process_state.Process.proc_pid
    let sys_unlink p = Test.ops.plan_unlink_at p.process_state.Process.proc_pid
    let sys_rename p = Test.ops.plan_rename_at p.process_state.Process.proc_pid
    let sys_symlink p = Test.ops.plan_symlink_at p.process_state.Process.proc_pid
    let sys_link p = Test.ops.plan_link_at p.process_state.Process.proc_pid
    let sys_truncate p = Test.ops.plan_truncate p.process_state.Process.proc_pid
    let sys_statfs () = Test.ops.plan_statfs ()
    let sys_memfd p = Test.ops.plan_memfd p.process_state.Process.proc_pid
  end

  module Sysio = struct
    let perform (th,arg) = Test.ops.io_run th arg
    let sys_read p = Test.ops.plan_read p.process_state.Process.proc_pid
    let sys_write p = Test.ops.plan_write p.process_state.Process.proc_pid
    let sys_vector p flag1 = Test.ops.plan_vector_io p.process_state.Process.proc_pid flag1
    let sys_positional p flag1 = Test.ops.plan_positional_io p.process_state.Process.proc_pid flag1
    let sys_getdents p = Test.ops.plan_getdents p.process_state.Process.proc_pid
    let sys_pipe p = Test.ops.plan_pipe p.process_state.Process.proc_pid
  end

  module Descriptor = struct
    let perform (p,arg) = Test.ops.descriptor_run p arg
    let seek = Test.ops.plan_seek
    let duplicate = Test.ops.plan_dup
    let duplicate_to = Test.ops.plan_dup3
    let control _ = Test.ops.plan_fcntl ()
    let ioctl () = Test.ops.plan_ioctl ()
    let close_range = Test.ops.plan_close_range
  end

  module Events = struct
    let native_perform arg = Test.ops.event_run arg
    let native_syscall arg = Test.ops.poll_run Test.thread arg
    let sys_eventfd p = Test.ops.plan_eventfd p.process_state.Process.proc_pid
    let sys_timer_create p = Test.ops.plan_timer_create p.process_state.Process.proc_pid
    let sys_timer_set p = Test.ops.plan_timer_set p.process_state.Process.proc_pid
    let sys_timer_get () = Test.ops.plan_timer_get ()
    let sys_epoll_create p = Test.ops.plan_epoll_create p.process_state.Process.proc_pid
    let sys_epoll_ctl p = Test.ops.plan_epoll_ctl p.process_state.Process.proc_pid
    let sys_epoll_wait p flag1 = Test.ops.plan_epoll_wait p.process_state.Process.proc_pid flag1
    let sys_ppoll p = Test.ops.plan_ppoll p.process_state.Process.proc_pid
    let sys_pselect () = Test.ops.plan_pselect ()
  end

  module Signal_calls = struct
    let perform = Test.ops.signal_run
    let sys_signal p flag1 flag2 = Test.ops.plan_signal p.process_state.Process.proc_pid flag1 flag2
    let sys_sigaction p = Test.ops.plan_sigaction p.process_state.Process.proc_pid
    let sys_invalid_sigprocmask word = Test.ops.plan_invalid_sigprocmask word
    let sys_sigprocmask th = Test.ops.plan_sigprocmask th.tid
    let sys_sigaltstack th = Test.ops.plan_sigaltstack th.tid
    let sys_sigsuspend th = Test.ops.plan_sigsuspend th.tid
    let sys_sigpending () = Test.ops.plan_sigpending ()
    let sys_sigtimedwait () = Test.ops.plan_sigtimedwait ()
    let sys_sigreturn th = Test.ops.plan_sigreturn th.tid
  end

  module Kernel_system = struct
    let run (thread,arg) = Test.ops.system_run thread arg
    let clock_gettime () = Test.ops.plan_clock_gettime ()
    let clock_getres () = Test.ops.plan_clock_getres ()
    let gettimeofday () = Test.ops.plan_gettimeofday ()
    let nanosleep () = Test.ops.plan_nanosleep ()
    let clock_nanosleep () = Test.ops.plan_clock_nanosleep ()
    let yield () = Test.ops.plan_yield ()
    let affinity () = Test.ops.plan_affinity ()
    let uname () = Test.ops.plan_uname ()
    let getlimit flag0 = Test.ops.plan_getlimit flag0
    let getusage () = Test.ops.plan_getusage ()
    let times () = Test.ops.plan_times ()
    let sysinfo () = Test.ops.plan_sysinfo ()
    let getrandom () = Test.ops.plan_getrandom ()
  end

  module Network = struct
    let perform (thread,arg) = Test.ops.network_run thread arg
    let sys_socketpair p = Test.ops.plan_socketpair p.process_state.Process.proc_pid
    let sys_socket p = Test.ops.plan_socket p.process_state.Process.proc_pid
    let sys_connect p = Test.ops.plan_connect p.process_state.Process.proc_pid
    let sys_bind p = Test.ops.plan_bind p.process_state.Process.proc_pid
    let sys_sockname p flag1 = Test.ops.plan_sockname p.process_state.Process.proc_pid flag1
    let sys_sendto _ p = Test.ops.plan_sendto p.process_state.Process.proc_pid
    let sys_recvfrom p = Test.ops.plan_recvfrom p.process_state.Process.proc_pid
    let sys_message_io p flag1 = Test.ops.plan_message_io p.process_state.Process.proc_pid flag1
  end

  let filesystem_effects = {Filesystem.arg=(fun _ -> assert false);path_arg=(fun _ -> assert false);extra=()}
  let filesystem_perform (Filesystem.Fs_done path) = path
  module Sysio_runtime = Sysio
  module Descriptor_runtime = Descriptor
  module Signal_calls_runtime = Signal_calls
  module Network_runtime = Network

  module Mapping = struct
    let brk = Test.ops.map_brk
    let mmap = Test.ops.map_mmap
    let high_munmap = Test.ops.map_high_munmap
    let high_madvise = Test.ops.map_high_madvise
    let munmap _ = assert false
    let mremap = Test.ops.map_mremap
    let dontneed = Test.ops.map_dontneed
    let perform = Test.ops.map_run
  end
  module Mapping_runtime = Mapping

  module Kernel_small = struct
    let native_flatten _ _ _ = ()
    let native_unmap _ arg _ _ _ = Test.ops.map_shared_unmap arg Test.process
    let flock arg _ _ = Test.ops.flock arg Test.process
  end

  module Process_calls = struct
    type call =
      | Call_execve | Call_exit | Call_exit_group | Call_wait4 | Call_set_tid
      | Call_getpid | Call_getppid | Call_gettid | Call_getresid | Call_getgroups
      | Call_setpgid | Call_getpgid | Call_setsid | Call_umask | Call_prctl
    let native_run (arg,path) call thread process =
      let action =
        match call with
        | Call_execve -> Test.ops.plan_execve
        | Call_exit -> Test.ops.plan_exit
        | Call_exit_group -> Test.ops.plan_exit_group
        | Call_wait4 -> Test.ops.plan_wait4
        | Call_set_tid -> Test.ops.plan_set_tid_address
        | Call_getpid -> Test.ops.plan_getpid
        | Call_getppid -> Test.ops.plan_getppid
        | Call_gettid -> Test.ops.plan_gettid
        | Call_getresid -> Test.ops.plan_getresid
        | Call_getgroups -> Test.ops.plan_getgroups
        | Call_setpgid -> Test.ops.plan_setpgid
        | Call_getpgid -> Test.ops.plan_getpgid
        | Call_setsid -> Test.ops.plan_setsid
        | Call_umask -> Test.ops.plan_umask
        | Call_prctl -> Test.ops.plan_prctl
      in
      Test.ops.process_run arg path thread.tid process.process_state.Process.proc_pid action
  end

  module Kernel_wait = struct
    let futex arg th = Test.ops.futex arg th.tid
  end

  module Socket = struct
    type view = Socket_pair of int | Socket_internet of int * int | Socket_missing | Socket_other
    let get_option _ _ _ _ _ = assert false
  end

  module Socket_memory = struct
    let perform ~clear_error:_ _ = assert false
  end

  module Kernel_envelope = struct
    type path_effects = {
      path_arg_read : int -> int; cstring : int -> string; trace : unit -> bool;
      info : string -> unit; expand : string -> string;
    }
    let path_arg effects index =
      Test.ops.path_argument Test.process Test.thread Test.number effects.path_arg_read index

    type noop = Noop_missing | Noop_other | Noop_pair
    type socket_effects = {
      arg : int -> int; lookup : int -> descriptor option;
      inspect : descriptor -> pair:(int -> unit) -> internet:(socket -> unit) -> other:(unit -> unit) -> unit;
      error : socket -> int; kind : socket -> int;
      pair : int -> Socket.view; internet_view : int -> int -> Socket.view;
      missing : unit -> Socket.view; other_view : unit -> Socket.view;
      noop : noop -> (unit -> unit); clear : socket -> unit -> unit;
      perform : Socket.view -> (unit -> unit) -> int -> int -> int -> int -> int;
    }
    let getsockopt_with effects = Test.ops.socket_option effects.arg Test.process

    type unknown_effects = {mem : unit -> bool; replace : unit -> unit; warn : unit -> unit}
    let unimplemented (_ : unknown_effects) _ = Test.ops.unimplemented Test.process Test.number
  end
