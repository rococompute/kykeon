module O = Kernel_file_providers_frozen
module A = Kernel_file_providers
module F = Kernel_filesystem
module S = Kernel_sysio
module Proc = Kernel_process

let require name test = if not test then failwith name
let copied text = Bytes.to_string (Bytes.of_string text)
let take_events () = let events = List.rev !(O.events) in O.events := []; events

let make_filesystem () =
  A.filesystem O.reg O.Guest.r_sp O.get_fd O.mkobj O.console_tty O.real_s O.install_fd O.apply_abi_writes

let make_io () =
  A.syscall_io O.get_fd O.trace
    (fun render -> O.Log.info (fun message ->
      let pid,text = render () in message "[%d] stderr: %S" pid text))
    O.obj_read O.obj_write O.shared_maps O.sysio_mirror_effects O.mkobj O.install_fd

let make_process () =
  let p = {O.process_state=Proc.initial 31 None (Hashtbl.create 4) (Hashtbl.create 4)} in
  let th = {
    O.tid=42;proc=p;ctx=7;clear_tid=0;alive=true;sigmask=0;
    altstack=(0,0,0);pending=[];interrupt=None;
  } in
  p,th

let () =
  let previous = O.filesystem_native and current = A.filesystem_intrinsics in
  List.iter (fun value ->
      require "native integer parser" (previous.F.parse_int value = current.F.parse_int value))
    ["";"123";"-8";"0xff";"broken";string_of_int min_int];
  List.iter (fun n ->
    require "map formatter"
      (previous.F.render_map n (n+3) "tail" = current.F.render_map n (n+3) "tail");
    require "stat formatter"
      (previous.F.render_stat n "name" 3 4 5 = current.F.render_stat n "name" 3 4 5))
    [0;-2;min_int;max_int];
  require "zero timestamp bits"
    (Int64.bits_of_float previous.F.time_zero = Int64.bits_of_float current.F.time_zero)

let check_filesystem () =
  let previous = O.filesystem_effects in
  let current, configure = make_filesystem () in
  let module N = F.NativeBindings in
  let p, th = make_process () in
  let cwd = copied "/borrowed-cwd" and exe = copied "/borrowed-exe" in
  let text = current.N.text p in
  let original_text = previous.N.text p in
  p.O.process_state <- Proc.with_exe (Proc.with_cwd p.O.process_state cwd) exe;
  require "partial callback reads current process state"
    (text F.Process_cwd == cwd && original_text F.Process_cwd == cwd &&
     text F.Process_exe == exe && original_text F.Process_exe == exe);
  require "live thread provider and exact register number"
    (current.N.sp th = previous.N.sp th &&
     take_events () = ["reg",[42;31];"reg",[42;31]]);
  let directory = current.N.directory 0o755 in
  let child = current.N.file (Some 0o600) (copied "payload") in
  (match current.N.node directory with
   | F.Node_directory entries -> require "directory borrows its exact table" (entries == Vfs.entries directory)
   | _ -> failwith "directory classification");
  let target = copied "link-target" in
  (match current.N.node (current.N.symlink target 0o777) with
   | F.Node_symlink data -> require "symlink borrows the raw target" (data == target)
   | _ -> failwith "symlink classification");
  let path = copied "stored path" in
  let first = current.N.make 11 path (F.Make_directory directory) in
  let second = current.N.make 11 path (F.Make_directory directory) in
  (match first.O.k, second.O.k with
   | O.Dirh (a,slot1), O.Dirh (b,slot2) ->
       require "directory handle retains node and fresh snapshot" (a == directory && b == directory && slot1 != slot2);
       require "object borrows the raw path" (first.O.opath == path)
   | _ -> failwith "directory object constructor");
  let object_ = current.N.make 31 path (F.Make_regular child) in
  require "install uses the same effect and argument order"
    (current.N.install p object_ true = previous.N.install p object_ true &&
     take_events () = ["install",[31;0;1];"install",[31;0;1]]);
  (match current.N.fd p 0 with
   | Some found -> require "fd projection preserves object identity" (found == object_)
   | None -> failwith "lost file descriptor");
  ignore (take_events ());
  let entry = current.N.view object_ in
  (match entry.F.object_type with
   | F.Object_regular found -> require "file view preserves node and path" (found == child && entry.F.object_path == path)
   | _ -> failwith "object view");
  let missing = "/__kykeon_file_providers_nonexistent__/missing" in
  require "actual Vfs.Err resolution handling"
    (current.N.resolve true "/" missing = previous.N.resolve true "/" missing);
  require "actual Vfs.Err parent handling"
    (current.N.parent "/" missing = previous.N.parent "/" missing);
  let fail = Failure (copied "raw resolution fault") in
  let caught = try
    ignore (Soma_effect.export (A.recover_path (fun _ -> None) (fun () -> raise fail)));
    false
  with error -> error == fail in
  require "a foreign exception keeps its original slot and object" caught;
  let mtime = 15.875 in
  current.N.mtime child mtime;
  require "mtime changes the real node" (child.Vfs.mtime == mtime);
  let value = {F.stat_mode=0o100600;stat_ino=23;stat_size=117;stat_device=9;stat_time=mtime} in
  List.iter(fun legacy ->
    O.abi_calls := []; previous.N.write_stat legacy 400 value; let old = !(O.abi_calls) in
    O.abi_calls := []; current.N.write_stat legacy 400 value;
    require "ABI write plans and deferred time conversions" (!(O.abi_calls) = old))
    [true;false];
  let args x = x + 18 and pathname _ = path in
  let configured = configure args pathname in
  require "configured record borrows the raw argument functions" (configured.N.arg == args && configured.N.path_arg == pathname);
  require "configured record shares static callbacks with its base"
    (configured.N.fd == current.N.fd && configured.N.view == current.N.view && configured.N.mtime == current.N.mtime);
  let assertion callback = try ignore(callback 2); None with Assert_failure found -> Some found in
  require "original default argument assertion site" (assertion previous.N.arg = assertion current.N.arg);
  require "original default path assertion site" (assertion previous.N.path_arg = assertion current.N.path_arg)

let[@inline never] observe_argument_scope make th =
  let payload = Bytes.make 33 'x' in
  let weak = Weak.create 1 in
  Weak.set weak 0 (Some payload);
  let effects = make th (fun index -> Char.code (Bytes.get payload index)) in
  Gc.full_major ();
  require "the live dictionary keeps the original argument callback"
    (effects.S.NativeBindings.arg 7 = Char.code 'x' && Weak.check weak 0);
  weak

let check_io () =
  let p,th = make_process () in
  let arg i = i+19 in
  let previous = O.sysio_effects th arg and current = make_io () th arg in
  let module N = S.NativeBindings in
  let directory = Vfs.mkdir_p "/__kykeon_file_providers_test_io" in
  let snapshot = ref None in
  let object_ = O.mkobj (O.Dirh (directory,snapshot)) in
  (match current.N.view object_ with
   | S.Object_directory (node, cell) ->
       require "raw directory node and snapshot refs remain borrowed" (node == directory && cell == snapshot)
   | _ -> failwith "I/O directory view");
  let entry = [|copied "name",directory|] in
  current.N.snapshot_set snapshot entry;
  require "snapshot setter stores its exact array" (Option.get (current.N.snapshot_get snapshot) == entry);
  require "argument and mirror callback types reuse their original handles"
    (current.N.arg == arg && current.N.mirror == O.sysio_mirror_effects);
  O.trace := true;
  require "trace reads the original live cell" (current.N.trace () && previous.N.trace ());
  O.trace := false;
  require "trace observes later mutation" (not (current.N.trace ()) && not (previous.N.trace ()));
  Hashtbl.replace O.shared_maps 405 [2,4,6];
  require "shared lookup observes the original table mutation" (current.N.shared 405 && previous.N.shared 405);
  Hashtbl.remove O.shared_maps 405;
  require "shared lookup observes removal" (not (current.N.shared 405) && not (previous.N.shared 405));
  current.N.assign_position object_ 37;
  require "location and position act on the original object" (object_.O.pos = 37 && current.N.position object_ = 37);
  require "read promise identity" (current.N.read object_ 411 19 == O.syscall_result);
  require "write promise identity" (current.N.write object_ "message" == O.syscall_result);
  require "I/O effects preserve raw thunk scope" (take_events () = ["read",[42;411;19];"write",[42;7]]);
  ignore (previous.N.read object_ 411 19); ignore (previous.N.write object_ "message");
  require "exact original I/O provider order" (take_events () = ["read",[42;411;19];"write",[42;7]]);
  let pipe = current.N.pipe_new (Buffer.create 8) 1 2 0 in
  List.iter(fun writing ->
    match (current.N.pipe_object pipe writing 17).O.k with
    | O.PipeW existing when writing -> require "pipe writer keeps borrowed buffer owner" (existing == pipe)
    | O.PipeR existing when not writing -> require "pipe reader keeps borrowed buffer owner" (existing == pipe)
    | _ -> failwith "pipe side")
    [true;false];
  let slot = current.N.slot_new () in
  let buffer = current.N.buffer_new 8 in
  current.N.slot_set slot buffer;
  require "native buffer slot preserves the payload" (Option.get (current.N.slot_get slot) == buffer);
  current.N.install true p object_ |> ignore;
  require "pipe install preserves object and cloexec" (
    let fd = Hashtbl.find p.O.process_state.Proc.proc_fds 0 in
    fd.O.obj == object_ && fd.O.cloexec
  );
  ignore (take_events ());
  let observations = ref 0 in
  let render () = incr observations; Soma_effect.export (Soma_effect.return (31,copied "message")) in
  current.N.log render;
  previous.N.log render;
  require "I/O logger uses the exact renderer on demand"
    (!observations = 2 && !(O.messages) = ["[31] stderr: \"message\"";"[31] stderr: \"message\""]);
  let old_scope = observe_argument_scope O.sysio_effects th in
  let new_scope = observe_argument_scope (make_io ()) th in
  Gc.full_major ();
  require "a dropped dictionary releases its argument callback on both routes"
    (not (Weak.check old_scope 0) && not (Weak.check new_scope 0));
  let allocations make =
    let before = Gc.allocated_bytes () in
    for _ = 1 to 20000 do ignore (Sys.opaque_identity (make th arg)) done;
    Gc.allocated_bytes () -. before
  in
  let old = allocations O.sysio_effects and checked = allocations (make_io ()) in
  require "dictionary construction does not allocate more than the original" (checked <= old);
  Printf.printf "I/O dictionary construction over 20000 calls allocated %.0f/%.0f bytes, original/checked.\n" old checked

let () =
  check_filesystem ();
  check_io ();
  print_endline "PASS: exact frozen filesystem and system I/O provider aliases, faults and effects."
