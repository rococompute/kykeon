module Frozen = Ocaml_vfs_root_reference

module type Root = sig
  val root : Vfs.node
  val now : (unit -> float) ref
  val disk : Blk.t option ref
  val next_ino : int ref
  val creation_native : (Vfs.kind, Vfs.node, int ref) Vfs_creation.primitives
  val content_operations : unit ->
    (Vfs.node, Vfs.kind, Vfs.data, Bytes.t, Blk.t, float) Vfs_content.operations
  val mk : Vfs.kind -> int -> Vfs.node
  val entries : Vfs.node -> (string, Vfs.node) Hashtbl.t
  val install : string -> Vfs.node -> unit
  val lookup : ?follow:bool -> cwd:string -> string -> Vfs.node option
  val resolve : ?follow:bool -> ?depth:int -> cwd:string -> string -> Vfs.node * string
  val normalize : cwd:string -> string -> string
  val new_file : ?mode:int -> string -> Vfs.node
  val write_file : string -> string -> unit
  val write_bytes : Vfs.node -> int -> Bytes.t -> int -> int -> int Lwt.t
  val read_string : Vfs.node -> string Lwt.t
end

let weak value =
  let slot = Weak.create 1 in
  Weak.set slot 0 (Some value);
  fun () -> Weak.check slot 0

let collect () = Gc.full_major (); Gc.full_major ()

let backing (node : Vfs.node) =
  match node.kind with Vfs.File file -> file.data | _ -> failwith "expected live VFS file"

let observe (module X : Root) run =
  let old_kind = X.root.kind and old_disk = !X.disk and old_clock = !X.now in
  let old_ino = !X.next_ino in
  Fun.protect
    ~finally:(fun () ->
      X.root.kind <- old_kind; X.disk := old_disk; X.now := old_clock; X.next_ino := old_ino)
    (fun () -> run (module X : Root))

let paths_and_aliases (module X : Root) =
  let table = Hashtbl.create 2 in
  X.root.kind <- Vfs.Dir table;
  assert (X.entries X.root == table);
  assert (X.creation_native.store 91 == X.next_ino && !(X.next_ino) = 91);
  let named = X.new_file ~mode:0o615 "old" in
  let borrowed_path = X.lookup ~follow:false in
  let finish_path = borrowed_path ~cwd:"/" in
  X.install "/file" named;
  assert (Option.get (finish_path "/file") == named && Hashtbl.find table "file" == named);
  let resolved, suffix = X.resolve ~depth:32 ~follow:false ~cwd:"/" "/file" in
  assert (resolved == named && named.mode = 0o615 && named.ino = 92);
  assert (X.normalize ~cwd:"/base" "../file" = "/file");
  let ops = X.content_operations () in
  let record = backing named and buffer = Bytes.of_string "new" in
  ops.put_buffer record buffer;
  ops.put_size record 3;
  assert (ops.buffer record == buffer && backing named == record && ops.mem_size record = 3);
  ops.store_memory named.kind buffer 2;
  let replacement = backing named in
  assert (replacement != record && ops.buffer replacement == buffer && ops.mem_size replacement = 2);
  let original = Lwt_main.run (X.read_string named) in
  X.write_file "/another" "created";
  let created = Lwt_main.run (X.read_string (Hashtbl.find table "another")) in
  suffix, original, created

let disk_update stop (module X : Root) =
  let context = Lwt.new_key () and events = ref [] in
  let note operation = events := (operation, Lwt.get context) :: !events in
  let pending, settle = Lwt.task () in
  let fault = Failure (Bytes.unsafe_to_string (Bytes.of_string "borrowed block fault")) in
  let node = X.mk (Vfs.File { data = Vfs.Disk { off = 3; size = 4 } }) 0o600 in
  let ops = X.content_operations () in
  X.now := (fun () -> note "early"; 1.);
  let[@inline never] begin_write () =
    let device : Blk.t =
      { size = 16384;
        read = (fun offset count ->
          note (Printf.sprintf "read:%d:%d" offset count);
          if stop = 1 then raise fault;
          pending) } in
    X.disk := Some device;
    assert (Option.get (ops.disk ()) == device);
    let bytes = Bytes.of_string "XY" in
    let device_alive = weak device and bytes_alive = weak bytes in
    let outcome =
      match Lwt.with_value context (Some 19) (fun () -> X.write_bytes node 1 bytes 0 2) with
      | result -> `Promise result
      | exception error -> assert (error == fault); `Throw in
    X.disk := None;
    assert (ops.disk () = None);
    outcome, device_alive, bytes_alive
  in
  let started, device_alive, bytes_alive = begin_write () in
  let stamp = Sys.opaque_identity 37.25 in
  X.now := (fun () -> note "late"; stamp);
  collect ();
  let before = device_alive (), bytes_alive () in
  let result = match started with
    | `Throw -> `Throw
    | `Promise result when stop = 1 ->
        (match Lwt.state result with
        | Lwt.Fail error when error == fault -> `Reject
        | _ -> failwith "throwing disk did not preserve its exception")
    | `Promise result ->
        assert (Lwt.is_sleeping result);
        Lwt.with_value context (Some 71) (fun () ->
          match stop with
          | 0 -> Lwt.wakeup settle "dddd"
          | 2 -> Lwt.wakeup_exn settle fault
          | _ -> Lwt.cancel result);
        (match Lwt.state result with
        | Lwt.Return 2 -> assert (node.mtime == stamp); `Write (Lwt_main.run (X.read_string node))
        | Lwt.Fail Lwt.Canceled -> `Cancel
        | Lwt.Fail error when error == fault -> `Reject
        | _ -> failwith "unexpected disk update result") in
  collect ();
  result, before, (device_alive (), bytes_alive ()), List.rev !events

let () =
  let old = (module Frozen : Root) and checked = (module Vfs : Root) in
  assert (observe old paths_and_aliases = observe checked paths_and_aliases);
  let error = Vfs_storage.inode_error 17 in
  (match error with Frozen.Err 17 -> () | _ -> assert false);
  (match error with Vfs.Err 17 -> () | _ -> assert false);
  for stop = 0 to 3 do
    let frozen = observe old (disk_update stop) in
    let source = observe checked (disk_update stop) in
    assert (frozen = source)
  done;
  print_endline "PASS: VFS root live cells, path/storage aliases, labelled tails and disk fault/clock/Weak scopes"
