let perform ops plan =
  let rec run plan =
    match Gradual_rt.check plan with
    | Memory_done value -> value
    | Memory_lookup (owner, page, next) -> run (next (ops.lookup owner page))
    | Memory_parent_lookup (owner, page, next) -> run (next (ops.parent_lookup owner page))
    | Memory_snapshot (owner, next) -> run (next (ops.snapshot owner))
    | Memory_current (owner, cursor, next) -> ops.current owner cursor; run next
    | Memory_end (owner, limit, next) -> ops.set_end owner limit; run next
    | Memory_spare (owner, pages, next) -> ops.spare owner pages; run next
    | Memory_chunks (owner, chunks, next) -> ops.chunks owner chunks; run next
    | Memory_zero (address, length, next) -> ops.raw_memset address zero length; run next
    | Memory_copy (dest, source, length, next) -> ops.raw_memmove dest source length; run next
    | Memory_allocate (alignment, length, next) -> run (next (ops.allocate alignment length))
    | other ->
      match perform_step ops other () with
      | Soma_effect.Continue next -> run next
      | Soma_effect.Finish value -> value
  in
  if Gradual_rt.is_exc_value ops then
    ((Soma_effect.loop ((Obj.magic perform_step ops), (Obj.magic plan))) ())
  else run plan
