
let () =
  let check condition = if not condition then failwith "file-object-key invariant" in
  let module Objects = Browser_tables.Objects in
  let table = Objects.create 4 in
  let key = mkobj Kernel_objects.Layout.Null in
  let alias = key in
  let h = Browser_object_key.hash key in
  Objects.replace table key 41;
  key.fl <- 1;
  key.pos <- 7;
  key.refs <- 2;
  key.opath <- "/renamed";
  key.k <- Kernel_objects.Layout.Zero;
  Gc.minor ();
  Gc.compact ();
  check (Browser_object_key.equal key alias);
  check (Browser_object_key.hash alias = h);
  check (Objects.find table alias = 41);
  let[@inline never] insert_transient () =
    let transient = mkobj Kernel_objects.Layout.Zero in
    check (Browser_object_key.hash transient <> h);
    check (not (Browser_object_key.equal transient key));
    Objects.replace table transient 99;
    let witness = Weak.create 1 in
    Weak.set witness 0 (Some transient);
    witness in
  let witness = insert_transient () in
  Gc.full_major ();
  Gc.full_major ();
  Objects.clean table;
  check (not (Weak.check witness 0));
  check (Objects.length table = 1);
  check (Objects.find table key = 41);
  print_endline "file-object-key mutation, compaction and weak collection passed"
