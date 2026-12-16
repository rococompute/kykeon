module Old = Ocaml_tar_public_reference

let header name kind link size =
  let block = Bytes.make 512 '\000' in
  let field offset text = Bytes.blit_string text 0 block offset (String.length text) in
  field 0 name;
  field 100 "0000640";
  field 124 (Printf.sprintf "%011o" size);
  field 136 "00000000143";
  Bytes.set block 156 kind;
  field 157 link;
  field 257 "ustar";
  Bytes.to_string block

let image =
  header "root" '5' "" 0 ^
  header "root/data" '0' "" 4 ^ "data" ^ String.make 508 '\000' ^
  header "root/link" '2' "data" 0 ^
  String.make 512 '\000'

let marker = Failure "disk read marker"
let key = Lwt.new_key ()

let read_tree () =
  let describe name =
    Option.map (fun (node : Vfs.node) ->
      let value = match node.kind with
      | Vfs.Dir _ -> `Dir
      | Vfs.File {data=Vfs.Disk {off; size}} -> `Range (off,size)
      | Vfs.Symlink name -> `Link name
      | _ -> failwith "unexpected TAR node" in
      node.mode, node.mtime, value
    ) (Vfs.lookup ~follow:false ~cwd:"/" name) in
  List.map describe ["/root"; "/root/data"; "/root/link"]

let observe load phase =
  Hashtbl.clear (Vfs.entries Vfs.root);
  let calls = ref [] in
  let pending, resolve = Lwt.task () in
  let read offset count =
    calls := (offset,count,Lwt.get key) :: !calls;
    if offset = 0 then match phase with
      | `Throw -> raise marker
      | `Fail -> Lwt.fail marker
      | `Pending | `Cancel -> pending
      | `Ready -> Lwt.return (String.sub image offset count)
    else Lwt.return (String.sub image offset count) in
  let block : Blk.t = { size = String.length image; read } in
  let made = try Ok (Lwt.with_value key (Some "TAR") (fun () -> load block))
             with error when error == marker -> Error error in
  let state () = match made with
    | Error error -> `Throw (error == marker)
    | Ok promise -> match Lwt.state promise with
      | Lwt.Sleep -> `Sleep
      | Lwt.Fail Lwt.Canceled -> `Cancelled
      | Lwt.Fail error -> `Fail (error == marker)
      | Lwt.Return value -> `Return value in
  let before = state (), read_tree () in
  (match phase, made with
   | `Pending, Ok _ -> Lwt.wakeup resolve (String.sub image 0 512)
   | `Cancel, Ok promise -> Lwt.cancel promise
   | _ -> ());
  before, state (), read_tree (), List.rev !calls

let () =
  assert (Tar.octal == Old.octal && Tar.cstr == Old.cstr && Tar.pax == Old.pax);
  List.iter (fun phase ->
    let frozen = observe Old.load phase in
    let actual = observe Tar.load phase in
    assert (frozen = actual)
  ) [`Ready; `Throw; `Fail; `Pending; `Cancel];
  let _, state, tree, calls = observe Tar.load `Pending in
  assert (match state with `Return _ -> true | _ -> false);
  assert (match tree with [Some (_,_,`Dir); Some (_,_,`Range (1024,4)); Some (_,_,`Link "data")] -> true | _ -> false);
  assert (Tar_read_checked.path_for 1025 2 = Some "/root/data");
  assert (Tar_read_checked.path_for 1025 4 = None);
  let disk : Blk.t = {size = String.length image; read = (fun _ _ -> raise Out_of_memory)} in
  Blk_read_checked.register disk Tar_read_checked.path_for;
  assert (match Blk_read_checked.read Blk.read_string disk 1025 2 with
          | exception Out_of_memory -> true | _ -> false);
  let pending, resolve = Lwt.wait () in
  let observed = Blk_read_checked.read (fun _ _ _ -> pending) disk 1024 4 in
  assert (observed == pending);
  Lwt.wakeup_exn resolve Out_of_memory;
  assert (match Lwt.state observed with Lwt.Fail Out_of_memory -> true | _ -> false);
  assert (List.for_all (fun (_,_,context) -> context = Some "TAR") calls);
  print_endline "PASS: public TAR retains raw field aliases, live disk ranges, exact read phases, and saved callback context."
