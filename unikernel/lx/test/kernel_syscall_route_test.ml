module D = Kernel_syscall_dispatch
module Frozen = Kernel_syscall_frozen_program

let high = 4096
let top = 8192
let bit b = if b then 1 else 0
let fault = Failure "exact dispatcher fault"
let require success detail = if not success then failwith detail

type mode = Ready | Pending | Reject

let run ~before ~mode ~injected number registers =
  let observed = ref [] and count = ref 0 in
  let emit name args =
    observed := (name, args) :: !observed;
    let current = !count in
    incr count;
    if injected = Some current then raise fault
  in
  let raw_promise, settle = Lwt.task () in
  let deliver () =
    match mode with
    | Ready -> Lwt.return 71
    | Pending -> raw_promise
    | Reject -> Lwt.fail fault
  in
  let receive family (name,args) =
    emit ("run:" ^ family ^ ":" ^ name) args;
    deliver ()
  in
  let result value = emit "return" [value]; Lwt.return value in
  let plan ((name,args) as action) = emit ("plan:" ^ name) args; action in
  let process thread = emit "process" [thread]; 11 in
  let arg th =
    emit "read provider" [th];
    fun i -> emit "read" [i]; registers.(i) in
  let path p th nr a =
    emit "path provider" [p;th;nr];
    fun i -> emit "path" [p;th;nr;i]; string_of_int (a i) in
  let file a path action =
    ignore (path 1); ignore (a 2);
    receive "file" action in
  let proc _ path th p ((name,_) as action) =
    if name = "execve" then ignore (path 0);
    emit "process-kind" [th;p];
    receive "process" action in
  let scalar family (name,args) = emit ("run:" ^ family ^ ":" ^ name) args; 19 in
  let state p = emit "map-state" [p]; 39 in
  let signed v = emit "signed" [v]; v - 13 in
  let close p n = emit "close" [p;n]; 23 in
  let flock a p = emit "flock" [p;a 0]; 31 in
  let socket a p = emit "getsockopt" [p;a 0]; 43 in
  let unknown p nr = emit "unimplemented" [p;nr]; -38 in
  let clone th x0 x1 x2 x3 x4 = emit "clone" [th;x0;x1;x2;x3;x4]; deliver () in
  let futex a th = emit "futex" [th;a 0]; deliver () in
  let unmap a p = emit "unmap" [p;a 0;a 1]; deliver () in
  let cache next = emit "cache" []; next () in
  let routes = {
    D.process; read_register = arg; path_argument = path; result;
    file_run = file; io_run = (fun _ _ action -> receive "io" action);
    descriptor_run = (fun _ _ action -> scalar "descriptor" action);
    event_run = (fun _ action -> scalar "event" action);
    poll_run = (fun _ _ action -> receive "poll" action);
    process_run = proc;
    signal_run = (fun _ action -> receive "signal" action);
    system_run = (fun _ _ action -> receive "system" action);
    network_run = (fun _ _ action -> receive "network" action);
    map_run = (fun _ action -> receive "mapping" action); map_state = state; signed32 = signed;
    map_brk = (fun s a0 -> plan ("brk",[s;a0]));
    map_mmap = (fun b t a0 a1 a2 a3 a4 a5 -> plan ("mmap",[b;t;a0;a1;a2;a3;a4;a5]));
    map_high_munmap = (fun s a0 a1 -> plan ("high_munmap",[s;a0;a1]));
    map_high_madvise = (fun s a0 a1 a2 -> plan ("high_madvise",[s;a0;a1;a2]));
    map_shared_unmap = unmap;
    map_mremap = (fun s a0 a1 a2 a3 -> plan ("mremap",[s;a0;a1;a2;a3]));
    map_dontneed = (fun s a0 a1 -> plan ("dontneed",[s;a0;a1]));
    close; flock; flush_cache = cache; clone; futex; socket_option = socket; unimplemented = unknown;
    plan_openat = (fun process -> plan ("openat", [process]));
    plan_read = (fun process -> plan ("read", [process]));
    plan_write = (fun process -> plan ("write", [process]));
    plan_vector_io = (fun process flag1 -> plan ("vector_io", [process; bit flag1]));
    plan_pwritev = (fun process -> plan ("pwritev", [process]));
    plan_positional_io = (fun process flag1 -> plan ("positional_io", [process; bit flag1]));
    plan_seek = ("seek", []);
    plan_getdents = (fun process -> plan ("getdents", [process]));
    plan_stat_at = (fun process flag1 -> plan ("stat_at", [process; bit flag1]));
    plan_stat = (fun process -> plan ("stat", [process]));
    plan_access_at = (fun process -> plan ("access_at", [process]));
    plan_readlink_at = (fun process -> plan ("readlink_at", [process]));
    plan_getcwd = (fun process -> plan ("getcwd", [process]));
    plan_chdir = (fun process -> plan ("chdir", [process]));
    plan_fchdir = (fun process -> plan ("fchdir", [process]));
    plan_mkdir_at = (fun process -> plan ("mkdir_at", [process]));
    plan_unlink_at = (fun process -> plan ("unlink_at", [process]));
    plan_rename_at = (fun process -> plan ("rename_at", [process]));
    plan_symlink_at = (fun process -> plan ("symlink_at", [process]));
    plan_link_at = (fun process -> plan ("link_at", [process]));
    plan_truncate = (fun process -> plan ("truncate", [process]));
    plan_statfs = (fun () -> plan ("statfs", []));
    plan_dup = ("dup", []);
    plan_dup3 = ("dup3", []);
    plan_fcntl = (fun () -> plan ("fcntl", []));
    plan_pipe = (fun process -> plan ("pipe", [process]));
    plan_ioctl = (fun () -> plan ("ioctl", []));
    plan_eventfd = (fun process -> plan ("eventfd", [process]));
    plan_timer_create = (fun process -> plan ("timer_create", [process]));
    plan_timer_set = (fun process -> plan ("timer_set", [process]));
    plan_timer_get = (fun () -> plan ("timer_get", []));
    plan_memfd = (fun process -> plan ("memfd", [process]));
    plan_epoll_create = (fun process -> plan ("epoll_create", [process]));
    plan_epoll_ctl = (fun process -> plan ("epoll_ctl", [process]));
    plan_epoll_wait = (fun process flag1 -> plan ("epoll_wait", [process; bit flag1]));
    plan_ppoll = (fun process -> plan ("ppoll", [process]));
    plan_pselect = (fun () -> plan ("pselect", []));
    plan_close_range = ("close_range", []);
    plan_execve = ("execve", []);
    plan_exit = ("exit", []);
    plan_exit_group = ("exit_group", []);
    plan_wait4 = ("wait4", []);
    plan_set_tid_address = ("set_tid_address", []);
    plan_getpid = ("getpid", []);
    plan_getppid = ("getppid", []);
    plan_gettid = ("gettid", []);
    plan_getresid = ("getresid", []);
    plan_getgroups = ("getgroups", []);
    plan_setpgid = ("setpgid", []);
    plan_getpgid = ("getpgid", []);
    plan_setsid = ("setsid", []);
    plan_umask = ("umask", []);
    plan_prctl = ("prctl", []);
    plan_signal = (fun process flag1 flag2 -> plan ("signal", [process; bit flag1; bit flag2]));
    plan_sigaction = (fun process -> plan ("sigaction", [process]));
    plan_invalid_sigprocmask = (fun base -> plan ("invalid_sigprocmask", [base]));
    plan_sigprocmask = (fun thread -> plan ("sigprocmask", [thread]));
    plan_sigaltstack = (fun thread -> plan ("sigaltstack", [thread]));
    plan_sigsuspend = (fun thread -> plan ("sigsuspend", [thread]));
    plan_sigpending = (fun () -> plan ("sigpending", []));
    plan_sigtimedwait = (fun () -> plan ("sigtimedwait", []));
    plan_sigreturn = (fun thread -> plan ("sigreturn", [thread]));
    plan_clock_gettime = (fun () -> plan ("clock_gettime", []));
    plan_clock_getres = (fun () -> plan ("clock_getres", []));
    plan_gettimeofday = (fun () -> plan ("gettimeofday", []));
    plan_nanosleep = (fun () -> plan ("nanosleep", []));
    plan_clock_nanosleep = (fun () -> plan ("clock_nanosleep", []));
    plan_yield = (fun () -> plan ("yield", []));
    plan_affinity = (fun () -> plan ("affinity", []));
    plan_uname = (fun () -> plan ("uname", []));
    plan_getlimit = (fun flag0 -> plan ("getlimit", [bit flag0]));
    plan_getusage = (fun () -> plan ("getusage", []));
    plan_times = (fun () -> plan ("times", []));
    plan_sysinfo = (fun () -> plan ("sysinfo", []));
    plan_getrandom = (fun () -> plan ("getrandom", []));
    plan_socketpair = (fun process -> plan ("socketpair", [process]));
    plan_socket = (fun process -> plan ("socket", [process]));
    plan_connect = (fun process -> plan ("connect", [process]));
    plan_bind = (fun process -> plan ("bind", [process]));
    plan_sockname = (fun process flag1 -> plan ("sockname", [process; bit flag1]));
    plan_sendto = (fun process -> plan ("sendto", [process]));
    plan_recvfrom = (fun process -> plan ("recvfrom", [process]));
    plan_message_io = (fun process flag1 -> plan ("message_io", [process; bit flag1]));
  } in
  let original thread =
    let p = process thread in
    let module Legacy = Frozen.Make (struct
      let ops = routes
      let high = high
      let top = top
      let number = number
      let thread = thread
      let process = p
    end) in
    Legacy.syscall {proc={process_state={proc_pid=p}};tid=thread} number
  in
  let stage =
    match (if before then original 7 else D.dispatch_with routes Kernel_syscall.classify high top 7 number) with
    | exception error -> require (error == fault) "synchronous fault identity"; `Throw
    | promise ->
        match Lwt.state promise with
        | Lwt.Return value -> `Return value
        | Lwt.Fail error -> require (error == fault) "rejection identity"; `Reject
        | Lwt.Sleep ->
            require (promise == raw_promise) "pending promise identity";
            Lwt.wakeup settle 17;
            require (Lwt.state promise = Lwt.Return 17) "pending settlement";
            `Pending
  in
  stage, List.rev !observed

let () =
  let tested = ref 0 in
  let compare number registers mode injected =
    let old = run ~before:true ~mode ~injected number registers in
    let current = run ~before:false ~mode ~injected number registers in
    if old <> current then failwith (Printf.sprintf "syscall route differs for %d" number);
    incr tested;
    snd old
  in
  let stage, events = run ~before:false ~mode:Ready ~injected:None 70 [|3;21;2;23;0;0|] in
  require (stage = `Return 71 && List.mem ("plan:pwritev", [11]) events) "pwritev dispatch";
  let numbers = List.filter ((<>) 70) (List.init 450 Fun.id) @ [min_int; -1; max_int] in
  List.iter (fun first ->
    List.iter (fun advice ->
      let registers = [|first;21;advice;23;24;25|] in
      List.iter (fun number ->
        List.iter (fun mode ->
          let observed = compare number registers mode None in
          for at = 0 to List.length observed - 1 do
            ignore (compare number registers mode (Some at))
          done)
        [Ready; Pending; Reject])
      numbers)
    [4; 22])
  [0; 2; 3; high-1; high; high+1];
  Printf.printf "PASS: %d checked syscall provider, ordered register, fault phase and raw promise cases.\n" !tested
