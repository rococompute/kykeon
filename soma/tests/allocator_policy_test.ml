(* Exercise the actual extracted policy; the legacy oracle stays frozen. *)
module P = Allocator_policy
module R = Ocaml_mem_reference
let rows xs = List.map (fun (r:P.range) -> r.start,r.len,r.dirty) xs
let legacy_rows xs = List.map (fun (r:R.range) -> r.start,r.len,r.dirty) xs
let () =
  let lo=R.lo and hi=R.lo+256*4096 in
  let rejected=ref 0 and compared=ref 0 in
  let check addr size xs =
    let stop=P.round_up(addr+size) in
    let safe=size>=0 && addr<=addr+size && addr+size<=stop &&
      lo<=P.round_down addr && P.round_down addr<=stop && stop<=hi in
    let actual=P.reserve_at lo hi addr size xs in
    if not safe then (assert(actual=None);incr rejected)
    else begin
      R.hi:=hi;
      R.free:=List.map(fun(r:P.range)->R.{start=r.start;len=r.len;dirty=r.dirty})xs;
      Guest.writes:=[];
      let ok=R.reserve_at addr size in
      match actual with
      |None->assert(not ok)
      |Some(out,zeros)->
        assert ok; assert(rows out=legacy_rows !R.free);
        let writes=List.rev_map(fun(r:P.range)->r.start,0,r.len)zeros in
        assert(writes= !Guest.writes); incr compared
    end in
  let xs=[P.{start=lo;len=8192;dirty=false};P.{start=lo+8192;len=hi-lo-8192;dirty=true}] in
  let edges=[min_int;min_int+1;-4097;-1;0;1;4095;4096;4097;lo;lo+13;hi;max_int-4095;max_int] in
  List.iter(fun addr->List.iter(fun size->check addr size xs)edges)edges;
  (* Equal starts can carry different lengths and zeroing requirements. *)
  let same_start = P.{start=lo; len=4096; dirty=true} in
  List.iter (fun input ->
    let remaining, taken = List.fold_left (P.cut_one hi hi) ([], []) input in
    assert (P.cut hi hi input = (P.RangeSort.sort remaining, taken)))
    [xs; List.rev xs; same_start :: xs; List.rev (same_start :: xs)];
  (* A1 from the plan, independent of our usual 2 MiB lower bound. *)
  assert(P.reserve_at 0x1000 0x40000000 0x2000 max_int xs=None);
  assert(P.reserve_at 0 max_int (max_int-4094) 0 xs=None);
  let rng=Random.State.make[|0x414c4c4f;0x50524f4f|]in
  for _=1 to 20000 do
    check (lo+Random.State.int rng (hi-lo+8192)-4096)
      (Random.State.int rng 65536) xs
  done;
  (* Ownership-preserving multi-step reserve/release histories. *)
  for _=1 to 200 do
    let state=ref(P.initial lo hi)and owned=ref[]in
    for _=1 to 100 do
      if !owned<>[] && Random.State.bool rng then begin
        let addr,size=List.hd !owned in owned:=List.tl !owned;
        state:=P.release addr size !state
      end else begin
        let size=(1+Random.State.int rng 16)*4096 in
        match P.allocation 4096 size !state with
        |None->()
        |Some addr->check addr size !state;
          match P.reserve_at lo hi addr size !state with
          |None->assert false
          |Some(out,_)->state:=out;owned:=(addr,size)::!owned
      end;
      let previous=ref lo in
      List.iter(fun(r:P.range)->assert(r.start>= !previous && r.len>0 && r.start+r.len<=hi);
        assert(r.start mod 4096=0 && r.len mod 4096=0);previous:=r.start+r.len)!state;
      assert(P.total_free !state+List.fold_left(fun n(_,size)->n+size)0 !owned=hi-lo)
    done
  done;
  Printf.printf "PASS: %d valid reservations match the frozen allocator; %d invalid requests rejected; 200 histories preserve enclosure, disjointness and memory totals.\n" !compared !rejected
