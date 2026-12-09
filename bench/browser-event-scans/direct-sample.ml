let sample ops counter address maximum entry () =
  let ops : (_, _, _, _, _, _) NativeBindings.effects = Gradual_rt.check ops in
  let mask = ops.entry_get entry Entry_mask in
  let obj = ops.entry_object entry in
  let now = ops.ready obj mask in
  let set = ops.entry_set entry in
  if eq now zero then set Entry_last zero else begin
    let reported = ops.report entry in
    let last = land0 (ops.entry_get entry Entry_last) now in
    set Entry_last last;
    let count = !counter in
    if lt count maximum && not (eq reported zero) then begin
      let slot = add0 address (mul count (Uint63.of_int 16)) in
      ops.write32 slot reported;
      let data = ops.entry_get entry Entry_data in
      ops.write64 (add0 slot (Uint63.of_int 8)) data;
      counter := add0 count one;
      set Entry_last (lor0 last reported);
      let generation = ops.generation obj in
      set Entry_generation generation;
      if not (eq (land0 mask (Uint63.of_int 1073741824)) zero) then
        set Entry_mask zero
    end
  end
