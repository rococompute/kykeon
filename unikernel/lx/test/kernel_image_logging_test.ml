open Kernel_proc_layout.Layout
module P = Kernel_process
module O = Kernel_image_logging_frozen

let require message passed = if not passed then failwith message

let make_owner value =
  {process_state=P.initial value None (Hashtbl.create 2) (Hashtbl.create 2)}

let old =
  let shared,private_ = O.image_logs in
  shared,private_,O.mapping_high_log

let checked =
  Kernel_image_logging.(
    image_shared O.Log.info, image_private O.Log.info, mapping_high O.Log.info)

let set_pid p pid = p.process_state <- {p.process_state with P.proc_pid=pid}
let drain () = let renders = List.rev !(O.pending) in O.pending := []; renders

let formatted (shared,private_,mapping) length address low stop =
  let p = make_owner 13 in
  O.calls := 0;
  O.messages := [];
  let shared = shared p length address low in
  let private_ = private_ p low stop length in
  let mapping = mapping p low in
  require "partial callbacks do not enter the logger" (!(O.calls)=0);
  shared stop;
  private_ address;
  mapping stop;
  require "full application feeds logger without rendering" (!(O.calls)=3 && !(O.messages)=[]);
  let renders = drain () in
  require "all three raw callbacks are pending" (List.length renders=3);
  List.iteri (fun index render ->
    set_pid p (40+index);
    Lwt.with_value O.scope (Some index) render) renders;
  set_pid p 57;
  (List.hd renders) ();
  List.rev !(O.messages)

let[@inline never] weak_log callback =
  let owner = make_owner 71 in
  let weak = Weak.create 1 in
  Weak.set weak 0 (Some owner);
  callback owner;
  weak

let check_lifetime (shared,private_,mapping) =
  let run callback =
    let weak = weak_log callback in
    Gc.full_major ();
    require "deferred callback retains owner" (Weak.check weak 0);
    List.iter (fun render -> render ()) (drain ());
    Gc.full_major ();
    require "rendered callback releases owner" (not (Weak.check weak 0));
    O.accept := false;
    let weak = weak_log callback in
    Gc.full_major ();
    O.accept := true;
    require "disabled logging releases owner" (not (Weak.check weak 0) && !(O.pending)=[])
  in
  List.iter run [(fun p -> shared p 13 2 3 4);(fun p -> private_ p 2 3 4 5);(fun p -> mapping p 2 3)];
  let fault = Failure "logger invocation" in
  O.logger_fault := Some fault;
  let raises callback = try callback (); false with error -> error==fault in
  List.iter (fun callback -> require "original logger fault escapes at invocation" (raises callback))
    [(fun () -> shared (make_owner 9) 1 2 3 4);(fun () -> private_ (make_owner 9) 1 2 3 4);
     (fun () -> mapping (make_owner 9) 1 2)];
  O.logger_fault := None

let () =
  List.iter (fun (length,address,low,stop) ->
    require "format text, signed words, late PID and repeated renderer context"
      (formatted old length address low stop = formatted checked length address low stop))
    [0,0,0,0;1,1,2,3;0xfffff,16,15,31;0x100000,256,32,63;
     max_int,min_int,0,(-1);min_int,max_int,(-1),min_int;(-1),(-1),min_int,max_int];
  check_lifetime old;
  check_lifetime checked;
  print_endline "PASS: three image/mapping logs preserve exact native formats, deferred PID reads, faults and Weak lifetimes."
