(* Pure policies lifted from kernel.ml at 4d0313f. Native handles and memory
   operations become explicit input snapshots/output plans in this oracle. *)
let u32 x = x land 0xffffffff
let s32 x = let x = u32 x in if x land 0x80000000 <> 0 then x - 0x100000000 else x
let pipe_cap = 65536
type poll_source =
  | Always | Tty of bool | PipeR of int * int | PipeW of int * int
  | Sockpair of int * int * int | Event of int | Timer of int * int * int
  | Epoll of bool | Datagram of bool | Stream of int * bool * int * bool
let poll = function
  | Always -> true, true, false
  | Tty readable -> readable, true, false
  | PipeR (queued, writers) -> queued > 0 || writers = 0, false, writers = 0
  | PipeW (queued, readers) -> false, queued < pipe_cap || readers = 0, readers = 0
  | Sockpair (rx, writers, tx) -> rx > 0 || writers = 0, tx < pipe_cap, writers = 0
  | Event count -> count > 0, true, false
  | Timer (ticks, next, now) -> ticks > 0 || (next > 0 && now >= next), false, false
  | Epoll ready -> ready, false, false
  | Datagram queued -> queued, true, false
  | Stream (queued, eof, error, connected) ->
      (queued > 0 || eof || error <> 0), ((connected && not eof) || error <> 0),
      (eof && queued = 0 && connected)
let ready_mask (r, w, h) ev =
  (if r && ev land 1 <> 0 then 1 else 0)
  lor (if w && ev land 4 <> 0 then 4 else 0)
  lor (if h then 0x10 lor (ev land 0x2000) else 0)
let epi_events ev current last generation lastgen =
  if ev land 0x0fffffff = 0 then 0
  else if ev land (1 lsl 31) = 0 then current
  else
    let fresh = if generation <> lastgen then current land (1 lor 0x10 lor 0x2000) else 0 in
    (current land lnot last) lor fresh
let timer_deadline deadlines = List.fold_left (fun acc next -> if next > 0 then min acc next else acc) max_int deadlines
let deliverable mask pending = List.exists (fun s -> mask land (1 lsl (s - 1)) = 0 || s = 9) pending
let shared_lookup mappings off len =
  List.find_map (fun (fo, fl, a) -> if off >= fo && off + len <= fo + fl then Some (a + (off - fo)) else None) mappings
let mirror_plan mappings pos size =
  List.filter_map (fun (fo, fl, a) ->
    let lo = max pos fo and hi = min (pos + size) (fo + fl) in
    if lo < hi then Some (a + (lo - fo), lo - pos, hi - lo) else None) mappings
let remove_ranges a l ranges =
  let e = a + l in
  List.concat_map (fun (s, n) ->
    let se = s + n in
    if se <= a || s >= e then [(s, n)]
    else (if s < a then [(s, a - s)] else []) @ if se > e then [(e, se - e)] else []) ranges
let map_len_at ranges a = List.find_map (fun (s, n) -> if s = a then Some n else None) ranges
let in_resv a ranges = List.exists (fun (s, l) -> a >= s && a < s + l) ranges
let wait_once ~alive ~deadline ~condition ~pending ~now =
  let events = ref [] in
  let record_event name = events := name :: !events in
  let outcome =
    if not alive then `Dead
    else (record_event `Condition; match condition with
      | Some value -> `Ok value
      | None -> record_event `Signals;
          if pending then `Intr
          else (record_event `Clock;
            if now >= deadline then `Timeout
            else `Pause (if deadline = max_int then None else Some (deadline - now))))
  in outcome, List.rev !events
