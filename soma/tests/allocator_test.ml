module Reference = Ocaml_mem_reference

type operation =
  | Allocate of int * int
  | Release of int * int
  | Reserve of int * int
  | Take of int * int
  | Query of int * int

type answer = Address of int option | Result of bool | Pieces of (int * int) list | Done

let reference = function
  | Allocate (align, len) -> Address (Reference.alloc ~align len)
  | Release (addr, len) -> Reference.release addr len; Done
  | Reserve (addr, len) -> Result (Reference.reserve_at addr len)
  | Take (lo, hi) -> Pieces (Reference.reserve_free_in lo hi)
  | Query (addr, len) -> Result (Reference.is_free addr len)

let ported = function
  | Allocate (align, len) -> Address (Mem.alloc ~align len)
  | Release (addr, len) -> Mem.release addr len; Done
  | Reserve (addr, len) -> Result (Mem.reserve_at addr len)
  | Take (lo, hi) -> Pieces (Mem.reserve_free_in lo hi)
  | Query (addr, len) -> Result (Mem.is_free addr len)

let checked = ref 0
let check op =
  Guest.writes := [];
  let expected = reference op in
  let expected_writes = !Guest.writes in
  Guest.writes := [];
  let actual = ported op in
  let state = List.map (fun (r : Mem.range) -> r.start, r.len, r.dirty) !Mem.free in
  let original = List.map (fun (r : Reference.range) -> r.start, r.len, r.dirty) !Reference.free in
  assert (expected = actual);
  assert (expected_writes = !Guest.writes);
  assert (original = state);
  assert (Reference.total_free () = Mem.total_free ());
  assert (Reference.runs () = Mem.runs ());
  incr checked;
  actual

let reset pages =
  Guest.layout := Some (Mem.lo, Mem.lo + pages * Mem.page);
  Reference.init (); Mem.init ()

let assert_invariants () =
  let rec loop stop = function
    | [] -> ()
    | (r : Mem.range) :: rest ->
        assert (r.start >= stop && r.start >= Mem.lo);
        assert (r.len > 0 && r.start + r.len <= !Mem.hi);
        assert (r.start mod Mem.page = 0 && r.len mod Mem.page = 0);
        loop (r.start + r.len) rest
  in
  loop Mem.lo !Mem.free

let () =
  let word_cases = [min_int; min_int + 1; -4097; -4096; -4095; -1; 0; 1;
                    4095; 4096; 4097; max_int - 4096; max_int - 1; max_int] in
  List.iter (fun value ->
    assert (Reference.round_up value = Mem.round_up value);
    assert (Reference.round_down value = Mem.round_down value)) word_cases;

  (* Clean reservations must remain sparse; reusing dirty pages zeroes only
     those pages, even when fitting spans an adjacent clean/dirty boundary. *)
  reset 16;
  let top = match check (Allocate (Mem.page, 2 * Mem.page)) with
    | Address (Some addr) -> addr | _ -> assert false in
  assert (!Guest.writes = []);
  ignore (check (Release (top, 2 * Mem.page)));
  assert (List.length !Mem.free = 2);
  assert (Mem.runs () = [Mem.lo, 16 * Mem.page]);
  assert (check (Allocate (Mem.page, 16 * Mem.page)) = Address (Some Mem.lo));
  assert (!Guest.writes = [top, 0, 2 * Mem.page]);
  assert (!Mem.free = []);
  assert (check (Allocate (Mem.page, Mem.page)) = Address None);

  (* Unaligned fixed mappings round both endpoints. Failed mappings leave
     the free list and native-write trace unchanged. *)
  reset 16;
  ignore (check (Reserve (Mem.lo + 13, Mem.page)));
  assert (Mem.total_free () = 14 * Mem.page);
  assert (check (Reserve (Mem.lo - Mem.page, Mem.page)) = Result false);
  assert (check (Reserve (!Mem.hi, Mem.page)) = Result false);
  ignore (check (Release (Mem.lo, 2 * Mem.page)));
  ignore (check (Take (Mem.lo + Mem.page, Mem.lo + 5 * Mem.page)));
  assert (!Guest.writes = []);
  assert_invariants ();

  (* Release owned intervals only, so randomized histories also exercise the
     real allocator invariant rather than double-freeing arbitrary memory. *)
  let rng = Random.State.make [|0x534f4d41; 0x4b594b45|] in
  for history = 1 to 200 do
    reset 256;
    let owned = ref [] in
    for step = 1 to 100 do
      let size = (1 + Random.State.int rng 32) * Mem.page in
      let addr = Mem.lo + Random.State.int rng 256 * Mem.page in
      (match Random.State.int rng 6 with
      | 0 when !owned <> [] ->
          let index = Random.State.int rng (List.length !owned) in
          let a, n = List.nth !owned index in
          owned := List.filteri (fun i _ -> i <> index) !owned;
          ignore (check (Release (a, n)))
      | 1 when Reference.is_free addr size ->
          assert (check (Reserve (addr, size)) = Result true);
          owned := (addr, size) :: !owned
      | 2 ->
          (match check (Take (addr, min !Mem.hi (addr + size))) with
          | Pieces pieces -> owned := pieces @ !owned | _ -> assert false)
      | 3 -> ignore (check (Query (addr, size)))
      | 4 -> ignore (check (Reserve (!Mem.hi + Mem.page, size)))
      | _ ->
          let align = Mem.page lsl Random.State.int rng 5 in
          match check (Allocate (align, size)) with
          | Address (Some a) -> assert (a mod align = 0); owned := (a, size) :: !owned
          | Address None -> () | _ -> assert false);
      assert_invariants ()
    done;
    List.iter (fun (addr, size) -> ignore (check (Release (addr, size)))) !owned;
    assert_invariants ();
    assert (Mem.total_free () = 256 * Mem.page)
  done;
  Printf.printf "PASS: %d allocator transitions match OCaml, including zeroing order; 28 signed-word boundary checks; 200 ownership-preserving histories.\n" !checked
