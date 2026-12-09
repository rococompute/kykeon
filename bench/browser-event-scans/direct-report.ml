let gen_of ops object0 =
  let ops = Gradual_rt.check ops in
  match Gradual_rt.check (ops.kind_of object0) with
  | Event (_, generation) -> generation ()
  | Reader pipe | Pair (pipe, _) -> ops.pipe_generation pipe
  | Socket socket -> ops.socket_generation socket
  | Terminal terminal -> ops.terminal_generation terminal
  | Always | Timer _ | Writer _ | Epoll _ -> zero

let epi_events ops entry =
  let ops = Gradual_rt.check ops in
  let mask = ops.entry_mask entry in
  let obj = ops.entry_object entry in
  let current = mask_for ops obj mask in
  let previous_generation = ops.entry_lastgen entry in
  let obj = ops.entry_object entry in
  let generation = gen_of ops obj in
  let previous = ops.entry_last entry in
  let mask = ops.entry_mask entry in
  epoll_events mask current previous generation previous_generation
