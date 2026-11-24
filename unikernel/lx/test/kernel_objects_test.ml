module Original = Ocaml_kernel_objects_reference
module Current = Kernel_objects_factory

let layout value =
  let raw = Obj.repr value in
  if Obj.is_int raw then `Immediate (Hashtbl.hash value)
  else `Block (Obj.tag raw, Obj.size raw)

let () =
  let path = Bytes.to_string (Bytes.of_string "/mutable-path") in
  let node = Vfs.root in
  let old_snapshot = ref (Some [|"root", node|]) in
  let new_snapshot = ref !old_snapshot in
  let old = Original.mkobj ~fl:(-1) ~path (Original.Dirh (node, old_snapshot)) in
  let current = Current.mkobj ~fl:(-1) ~path (Current.Dirh (node, new_snapshot)) in
  assert (current.fl = old.fl && current.pos = old.pos && current.refs = old.refs);
  assert (old.opath == path && current.opath == path);
  assert (layout old = layout current && layout old.k = layout current.k);
  (match current.k with
   | Current.Dirh (borrowed, snapshot) ->
       assert (borrowed == node && snapshot == new_snapshot);
       snapshot := None
   | _ -> assert false);
  assert (Option.is_none !new_snapshot && Option.is_some !old_snapshot);
  let pipe : Current.pipe = { pbuf = Buffer.create 16; readers = 1; writers = 2; pgen = 0 } in
  let original_pipe : Original.pipe =
    { pbuf = pipe.pbuf; readers = 1; writers = 2; pgen = 0 }
  in
  let borrowed = Current.Sockpair { rx = pipe; tx = pipe; creator_pid = -7 } in
  assert (layout borrowed = layout (Original.Sockpair {
    rx = original_pipe; tx = original_pipe; creator_pid = -7;
  }));
  (match borrowed with
   | Current.Sockpair endpoints ->
       assert (endpoints.rx == pipe && endpoints.tx == pipe);
       endpoints.rx.readers <- 8;
       assert (endpoints.tx.readers = 8 && endpoints.creator_pid = -7)
   | _ -> assert false);
  let event = Current.Event { cnt = -2; sema = true; egen = 0 } in
  assert (layout event = layout (Original.Event { cnt = -2; sema = true; egen = 0 }));
  (match event with
   | Current.Event fields ->
       fields.cnt <- min_int;
       fields.egen <- max_int;
       assert (fields.cnt = min_int && fields.egen = max_int && fields.sema)
   | _ -> assert false);
  let timer = Current.Timer { next = 8; interval = 7; ticks = 6 } in
  assert (layout timer = layout (Original.Timer { next = 8; interval = 7; ticks = 6 }));
  assert (Kernel_objects.null_kind == Current.Null);
  assert (layout Current.Null = layout Original.Null &&
          layout Current.Zero = layout Original.Zero &&
          layout Current.Rand = layout Original.Rand);
  let registration : Current.epi = { ev = 3; data = -1; eobj = current; last = 0; lastgen = 0 } in
  let table = Hashtbl.create 1 in
  Hashtbl.add table 5 registration;
  let epoll = Current.mkobj (Current.Epoll table) in
  assert (epoll.fl = (Original.mkobj Original.Null).fl);
  (match epoll.k with
   | Current.Epoll live ->
       assert (live == table && (Hashtbl.find live 5).eobj == current)
   | _ -> assert false);
  Printf.printf "PASS: native kernel object layout, flags and borrowed mutable storage match OCaml.\n%!"
