(* Regression oracle: unikernel/lx/mem.ml at Kykeon b10edaf. Tests only;
   the production policy lives in soma/allocator.soma. *)
(* Guest "physical = virtual" memory: the identity-mapped solo5 user memory
   below the unikernel image, which config.ml links high (~text_start) and
   declares (~user_memory).  Non-PIE ELF executables are linked at 0x400000 or
   0x1000000, so they fit below the unikernel.

   Page-granular first-fit allocator over a sorted free list.  Each free range
   remembers whether it may hold stale data ("dirty"); memory that has never
   been handed out is known to be zero (hvt guest memory starts zeroed), so
   large reservations (PROT_NONE arenas, thread stacks) cost nothing. *)

let page = 4096
let round_up x = (x + page - 1) land lnot (page - 1)
let round_down x = x land lnot (page - 1)

type range = { start : int; len : int; dirty : bool }

let lo = 0x200000 (* Bun-built CLIs (claude) link at 2 MiB *)
let hi = ref 0
let free : range list ref = ref []

let init () =
  (match Guest.user_memory () with
  | Some (start, stop) when start <= lo && stop > lo ->
      (* the solo5 user memory config.ml declares: the only memory guest code
         may run in *)
      hi := round_down stop
  | Some (start, stop) ->
      failwith (Printf.sprintf "solo5 user memory [0x%x, 0x%x) does not cover 0x%x" start stop lo)
  | None -> failwith "no solo5 user memory 'guest': build with a solo5 that has it (0.13.0+hvf.4 or later)");
  free := [ { start = lo; len = !hi - lo; dirty = false } ];
  Guest.set_bounds lo !hi

let total_free () = List.fold_left (fun a r -> a + r.len) 0 !free

let zero r = if r.dirty then Guest.raw_memset r.start 0 r.len (* physical *)

(* Insert [start,len) back, coalescing with neighbours. *)
let release start len =
  let start = round_down start and len = round_up len in
  if len > 0 then begin
    let rec ins = function
      | [] -> [ { start; len; dirty = true } ]
      | r :: rest when r.start + r.len <= start -> r :: ins rest
      | rest -> { start; len; dirty = true } :: rest
    in
    let rec merge = function
      (* only like with like: a freed (dirty) range merged into never-used
         memory would mark all of it dirty, and the next allocation there
         would zero-fill, and so make resident, memory nothing ever touched *)
      | a :: b :: rest when a.start + a.len = b.start && a.dirty = b.dirty ->
          merge ({ start = a.start; len = a.len + b.len; dirty = a.dirty } :: rest)
      | a :: rest -> a :: merge rest
      | [] -> []
    in
    free := merge (ins !free)
  end

(* Take a specific range out of the free list (MAP_FIXED, ELF segments).
   Pieces that were not free are assumed to belong to the caller already
   (MAP_FIXED over an existing mapping), and are zeroed. *)
let reserve_at start len =
  let start = round_down start and stop = round_up (start + len) in
  if start < lo || stop > !hi then false
  else begin
    let out = ref [] in
    List.iter
      (fun r ->
        let rs = r.start and re = r.start + r.len in
        if re <= start || rs >= stop then out := r :: !out
        else begin
          if rs < start then out := { r with len = start - rs } :: !out;
          if re > stop then out := { r with start = stop; len = re - stop } :: !out;
          let s = max rs start and e = min re stop in
          zero { start = s; len = e - s; dirty = r.dirty }
        end)
      !free;
    free := List.sort (fun a b -> compare a.start b.start) !out;
    true
  end

(* Allocate [len] bytes anywhere, zeroed, aligned to [align]. Prefers the top
   of the region so that brk/ELF space at the bottom stays free. *)
(* The free list keeps clean and dirty memory apart, so one stretch of free
   memory can be several adjacent ranges: fitting and checking go by the
   stretches (start, len), and reserve_at zeroes only their dirty parts. *)
let runs () =
  List.rev
    (List.fold_left
       (fun acc r ->
         match acc with
         | (s, l) :: rest when s + l = r.start -> (s, l + r.len) :: rest
         | _ -> (r.start, r.len) :: acc)
       [] !free)

let alloc ?(align = page) len =
  let len = round_up len in
  let fits (rs, rl) =
    let s = (rs + rl - len) land lnot (align - 1) in
    if s >= rs then Some s else None
  in
  (* the highest stretch that fits *)
  match List.fold_left (fun found r -> match fits r with Some s -> Some s | None -> found) None (runs ()) with
  | None -> None
  | Some s ->
      ignore (reserve_at s len);
      Some s

let is_free start len =
  List.exists (fun (s, l) -> s <= start && start + len <= s + l) (runs ())

(* Take every free piece of [start, stop) (no zeroing); returns the pieces. *)
let reserve_free_in start stop =
  let got = ref [] and out = ref [] in
  List.iter
    (fun r ->
      let rs = r.start and re = r.start + r.len in
      if re <= start || rs >= stop then out := r :: !out
      else begin
        if rs < start then out := { r with len = start - rs } :: !out;
        if re > stop then out := { r with start = stop; len = re - stop } :: !out;
        let s = max rs start and e = min re stop in
        got := (s, e - s) :: !got
      end)
    !free;
  free := List.sort (fun a b -> compare a.start b.start) !out;
  !got
