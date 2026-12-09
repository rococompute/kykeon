exception Probe of int
let exercise scenario mask fail_at report =
  let log = ref [] and i = ref 0 in
  let observe name x =
    incr i; log := name :: !log;
    if !i = fail_at then raise (Probe !i);
    x in
  let field name n = fun _ -> observe name n in
  let kind obj =
    let get name n () = observe name n in
    let k = match obj with
    | 0 -> Always | 1 -> Terminal 1 | 2 -> Reader 2 | 3 -> Writer 3
    | 4 -> Pair (4, 5) | 5 -> Event (get "count" (scenario mod 2), get "gen" 7)
    | 6 -> Timer (get "ticks" (scenario mod 2), get "deadline" 8)
    | 7 -> Epoll 7 | _ -> Socket 8 in
    observe ("kind" ^ string_of_int obj) k in
  let object_calls = Array.make 3 0 in
  let object_for e =
    object_calls.(e) <- object_calls.(e) + 1;
    let obj = if e > 0 then e + 3 else
      (scenario + (if object_calls.(e) mod 2 = 0 then scenario / 9 else 0)) mod 9 in
    observe "object" obj in
  let ops = {kind_of=kind;readable=field "readable" true;
    terminal_generation=field "terminal_gen" 4;
    pipe_size=(fun n -> observe "size" (n mod 2));pipe_readers=field "readers" 1;
    pipe_writers=field "writers" 2;pipe_generation=field "pipe_gen" 3;
    clock=field "clock" 11;socket_type=field "type" (scenario mod 3);
    socket_queue=field "queue" true;socket_flow=field "flow" true;
    socket_error=field "err" 0;socket_eof=field "eof" false;
    socket_size=field "socksize" 10;socket_generation=field "socket_gen" 3;
    entry_mask=(fun e -> observe "mask" (if e=0 then mask else 5));
    entry_last=field "last" (scenario mod 4);entry_lastgen=field "lastgen" (scenario mod 8);
    entry_object=object_for;fold=(fun _ visit init ->
      ignore (observe "fold" ()); List.fold_left (fun last e -> visit e last) init [1;2])} in
  let result = try Ok (report ops 0) with Probe n -> Error n in
  result,List.rev !log
let () =
  let cases = ref 0 in
  for i=0 to 80 do
    List.iter (fun mask ->
      let _,trace=exercise i mask 0 reference_report in
      for fail=0 to List.length trace do
        let a=exercise i mask fail reference_report in
        let b=exercise i mask fail epi_events in
        if a<>b then failwith (Printf.sprintf "scenario %d, mask %d, callback %d" i mask fail);
        incr cases
      done) [0;1;4;5;16;0x80000001;0x40000005]
  done;
  Printf.printf "%d ordered callback and exception comparisons passed\n" !cases
