module S = Kernel_syscall_support
module E = Kernel_envelope
module Objects = Kernel_objects.Layout

let require name result = if not result then failwith name
let fault = Failure "native syscall provider fault"

let path_probe checked =
  let trace = ref false and stages = ref [] in
  let emit name = stages := name :: !stages in
  let text = Bytes.to_string (Bytes.of_string "borrowed/path") in
  let read ?max address =
    require "default C string bound" (max = None);
    require "address from argument provider" (address = 19);
    trace := true;
    emit "cstring";
    text
  in
  let log path = require "trace borrows the path" (path == text); emit "info" in
  let expand path = require "expand borrows the path" (path == text); emit "expand"; path in
  let arg index = require "requested path argument" (index = 2); emit "arg"; 19 in
  let invoke =
    if checked then S.path_provider read trace log expand arg
    else fun index ->
      E.path_arg {path_arg_read=arg; cstring=read; trace=(fun () -> !trace); info=log; expand} index
  in
  require "a partial path callback is idle" (!stages = []);
  require "expanded path alias" (invoke 2 == text);
  List.rev !stages

let unknown_probe checked =
  let table = Hashtbl.create 4 and stages = ref [] in
  let warn () =
    stages := Hashtbl.mem table 731 :: !stages;
    raise fault
  in
  let invoke nr warning =
    if checked then S.unknown_provider Hashtbl.mem Hashtbl.replace table 38 nr warning
    else E.unimplemented {
      mem=(fun () -> Hashtbl.mem table nr);
      replace=(fun () -> Hashtbl.replace table nr ());
      warn=warning;
    } 38
  in
  (match invoke 731 warn with
   | exception error -> require "raw reporting fault" (error == fault)
   | _ -> failwith "report swallowed its synchronous fault");
  require "same syscall already reported" (invoke 731 (fun () -> assert false) = -38);
  List.rev !stages

let socket_probe ?(clear=false) checked descriptor =
  let stages = ref [] in
  let emit name value = stages := (name,value) :: !stages in
  let arg i =
    emit "read" i;
    match i with
    | 1 -> if clear then 1 else min_int
    | 2 -> if clear then 4 else 2
    | 3 | 4 -> 0
    | _ -> i
  in
  let lookup n = emit "lookup" n; descriptor in
  let outcome =
    if checked then S.socket_provider () arg lookup
    else
      E.getsockopt_with {
        arg; lookup;
        inspect=(fun descriptor ~pair ~internet ~other ->
          match descriptor.Objects.obj.Objects.k with
          | Objects.Sockpair pair_state -> pair pair_state.creator_pid
          | Objects.Sock socket -> internet socket
          | _ -> other ());
        error=(fun socket -> socket.Objects.serr); kind=(fun socket -> socket.Objects.stype);
        pair=(fun creator -> Kernel_socket.Socket_pair creator);
        internet_view=(fun kind error -> Kernel_socket.Socket_internet (kind,error));
        missing=(fun () -> Kernel_socket.Socket_missing); other_view=(fun () -> Kernel_socket.Socket_other);
        noop=(function
          | E.Noop_missing -> (fun () -> ())
          | E.Noop_other -> (fun () -> ())
          | E.Noop_pair -> (fun () -> ()));
        clear=(fun socket () -> socket.Objects.serr <- 0);
        perform=(fun view clear_error level option data length ->
          Kernel_socket_runtime.perform ~clear_error (Kernel_socket.get_option view level option data length));
      }
  in
  outcome, List.rev !stages

let () =
  require "path trace and borrowing" (path_probe true = path_probe false);
  require "warn observes the existing deduplication cell" (unknown_probe true = [true] && unknown_probe false = [true]);
  let descriptor k = Some {
    Objects.obj = {Objects.k; fl=0; pos=0; refs=1; opath=""}; cloexec=false;
  } in
  let pipe () = {Objects.pbuf=Buffer.create 16; readers=1; writers=1; pgen=0} in
  let socket = {
    Objects.domain=2; stype=1; flow=None; connecting=false; rx=Buffer.create 16;
    eof=false; serr=17; lport=0; peer=None; udpq=Queue.create (); wq=Lwt.return_unit; sgen=0;
  } in
  let pair = Objects.Sockpair {rx=pipe (); tx=pipe (); creator_pid=13} in
  List.iter (fun fd ->
    require "getsockopt native records and ordered reads"
      (socket_probe true fd = socket_probe false fd))
    [None; descriptor Objects.Null; descriptor pair; descriptor (Objects.Sock socket)];
  require "unsupported level keeps the borrowed socket error cell" (socket.Objects.serr = 17);
  let original = socket_probe ~clear:true false (descriptor (Objects.Sock socket)) in
  require "original clear runs on the borrowed socket" (socket.Objects.serr = 0);
  socket.Objects.serr <- 17;
  require "checked clear runs in the same phase on the borrowed socket"
    (socket_probe ~clear:true true (descriptor (Objects.Sock socket)) = original && socket.Objects.serr = 0);
  print_endline "PASS: syscall providers keep optional path reads, live trace/table state, borrowed raw paths, exact faults and socket argument order."

let () =
  let module Layout = Kernel_proc_layout.Layout in
  let proc id = {
    Layout.process_state = Kernel_process.initial id None (Hashtbl.create 4) (Hashtbl.create 4);
  } in
  let origin = proc 11 and replacement = proc 17 in
  let thread = {
    Layout.tid=23; proc=origin; ctx=5; clear_tid=0; alive=true; sigmask=0;
    altstack=(0,0,0); pending=[]; interrupt=None;
  } in
  let events = ref [] and sync_fault = ref false in
  let record name args = events := (name,args) :: !events in
  let pending, _ = Lwt.task () in
  let reg captured index =
    require "assembled register keeps its raw thread" (captured == thread);
    record "register" [index];
    captured.Layout.proc <- replacement;
    index + 20
  in
  let ret value = record "return" [value]; pending in
  let close owner number =
    require "dispatch keeps the original process snapshot" (owner == origin);
    record "close" [number];
    71
  in
  let clone owner a b c d e =
    require "assemble passes the actual thread to clone" (owner == thread);
    record "clone" [a;b;c;d;e];
    pending
  in
  let sync () =
    record "sync" [];
    if !sync_fault then raise fault
  in
  let filesystem_native = {
    Kernel_filesystem.parse_int=int_of_string_opt; length=String.length; substring=String.sub;
    basename=Filename.basename; sort_ranges=List.sort;
    render_map=(fun _ -> assert false); render_stat=(fun _ -> assert false); time_zero=0.;
  } in
  let network_native = {
    Kernel_network.data_length=String.length;data_byte=(fun _ -> assert false);data_slice=String.sub;
  } in
  let filesystem_effects arg _ =
    record "filesystem" [arg 3];
    raise fault
  in
  let unreachable _ = assert false in
  let routes =
    Kernel_syscall_providers.assemble
      reg ret (ref false) (fun ?max:_ _ -> assert false) unreachable
      filesystem_native filesystem_effects unreachable
      unreachable (fun ?arg:_ _ -> assert false) (fun ?arg:_ ?wait:_ () -> assert false)
      (fun ?deadline:_ _ _ -> assert false) (fun ~arg:_ ~path:_ -> assert false)
      unreachable unreachable unreachable network_native
      unreachable unreachable (Hashtbl.create 4) unreachable close unreachable 4096 9
      clone unreachable sync (Hashtbl.create 4) unreachable 38
  in
  require "assembly does not invoke a dynamic provider" (!events = []);
  let enter = Kernel_syscall_dispatch.dispatch_with routes Kernel_syscall.classify 4096 8192 thread in
  let trace expected =
    require "assembled provider invokes its original phases" (List.rev !events = expected);
    events := [];
    thread.Layout.proc <- origin
  in
  require "compatibility return preserves raw promise identity" (enter 435 == pending);
  trace ["return",[-38]];
  require "close preserves raw promise identity" (enter 57 == pending);
  trace ["register",[0];"close",[20];"return",[71]];
  require "clone borrows the actual pending promise" (enter 220 == pending);
  trace ["register",[4];"register",[3];"register",[2];"register",[1];"register",[0];"clone",[20;21;22;23;24]];
  (match enter 56 with
   | exception error -> require "filesystem setup throws its original exception" (error == fault)
   | _ -> failwith "filesystem setup changed its synchronous fault phase");
  trace ["register",[3];"filesystem",[23]];
  require "cache sync returns the actual provider promise" (enter 226 == pending);
  trace ["sync",[];"return",[0]];
  sync_fault := true;
  (match enter 226 with
   | exception error -> require "cache sync throws its original exception" (error == fault)
   | _ -> failwith "cache sync changed its synchronous fault phase");
  trace ["sync",[]];
  print_endline "PASS: actual checked assembly preserves process and thread aliases, register order, raw promises and synchronous native faults."
