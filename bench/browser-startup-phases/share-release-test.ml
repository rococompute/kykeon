let reference = function [] -> [] | a::rest -> merge_from a rest
let check xs =
  let result=merge0 xs in
  assert (result=reference xs);
  if result=xs then assert (result==xs)
let mk s l d = {start=s;len=l;dirty=d}
let () =
  let rng=Random.State.make [|66345|] in
  for n=0 to 40000 do
    let next=ref (if n mod 7=0 then max_int-8191 else -8192) in
    let xs=List.init (Random.State.int rng 70) (fun _ ->
      let addr= !next in
      let len=(Random.State.int rng 4)*4096 in
      next:=addr+len+(Random.State.int rng 3-1)*4096;
      mk addr len (Random.State.bool rng)) in
    check xs; check (List.rev xs)
  done;
  let tail=[mk 65536 4096 false; mk 77824 4096 true] in
  let merged=merge0 (mk 0 4096 true::mk 4096 4096 true::tail) in
  assert(List.tl merged==tail);
  print_endline "round,case,length,join,iterations,cpu_seconds,minor_words";
  for round=0 to 7 do
   List.iter(fun length ->
    List.iter(fun boundary ->
      let xs=List.init length(fun i->mk (8192*i - (if i>boundary && boundary>=0 then 4096 else 0)) 4096 true)in
      check xs;
      let iterations=max 100 (50000/length) in
      let bench name fn =
        Gc.minor(); let before=Gc.minor_words() in let start=Sys.time() in
        for _i=1 to iterations do ignore(Sys.opaque_identity (fn xs)) done;
        let elapsed=Sys.time()-.start and words=Gc.minor_words()-.before in
        Printf.printf "%d,%s,%d,%d,%d,%.9f,%.0f\n" round name length boundary iterations elapsed words in
      if round mod 2=0 then (bench "control" reference;bench "sharing" merge0)
      else (bench "sharing" merge0;bench "control" reference)
    )[-1;0;length/2;length-2]
   )[8;128;1024]
  done
