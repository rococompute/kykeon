module Stream_packet = Soma_algebraic_f5c279ef3344321048cd62fb9a4829f217eeb49ae0da0c9121025f277b9bfdd8

let receive_queued_stream (ch : Stream_packet.channel) (rx : Kernel_objects.Layout.pipe) notify msg address capacity =
  let queue = ch.packets in
  let first = Queue.peek queue in
  let first_length = String.length first.bytes - first.offset in
  (* A single guest page keeps all payload copies within the first validated mapping. *)
  let limit = min capacity (4096 - (address land 4095)) in
  if first.rights <> [] || first_length <= 0 || first_length >= limit then None
  else
    let rec copy count bytes last_piece sequence =
      if bytes = limit || count = 16 then count, bytes, last_piece
      else match sequence () with
      | Seq.Nil -> count, bytes, last_piece
      | Seq.Cons ((packet : Stream_packet.packet), tail) ->
        let length = String.length packet.bytes - packet.offset in
        if packet.rights <> [] || packet.pid.global <> first.pid.global || length <= 0 then count, bytes, last_piece
        else
          let n = min length (limit - bytes) in
          Guest.poke_sub (address + bytes) (Bytes.unsafe_of_string packet.bytes) packet.offset n;
          if n < length then count, bytes + n, n
          else copy (count + 1) (bytes + n) 0 tail
    in
    let consumed, bytes, partial = copy 0 0 0 (Queue.to_seq queue) in
    Browser_unix_io.end_message msg;
    for _i = 1 to consumed do ignore (Queue.pop queue) done;
    if partial > 0 then begin
      let head = Queue.peek queue in
      head.offset <- head.offset + partial
    end;
    ch.bytes <- ch.bytes - bytes;
    Buffer.truncate rx.pbuf (Queue.length queue);
    rx.pgen <- rx.pgen + 1;
    notify ();
    Some bytes

let try_receive close notify pid_for ids install (ep : Stream_packet.endpoint) rx nr msg flags ctrl capacity ranges () =
  let result =
    if nr = 212 && ep.stream && not ep.rx.passcred && flags land (lnot 0x40000040) = 0
       && Queue.length ep.rx.packets > 1 then
      match ranges with
      | [(address, length)] -> receive_queued_stream ep.rx rx notify msg address length
      | _ -> None
    else None in
  match result with
  | Some _ -> result
  | None -> ordinary_receive close notify pid_for ids install ep rx nr msg flags ctrl capacity ranges ()
