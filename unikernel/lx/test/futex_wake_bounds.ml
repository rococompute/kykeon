(* Test-only client of the actual generated lifecycle executor. *)
let checked = ref 0
let require value = incr checked; if not value then failwith "futex bound/observation mismatch"
let fault = Failure "futex callback"
let run ?(start=0) ?(fail_at=None) count limit =
 let initial = List.init count (fun i -> i,i) in
 let table = ref (Some initial) and wakes = ref [] and stages = ref [] and emitted = ref 0 in
 let at name = stages := name :: !stages in
 let unused _ = failwith "unrelated lifecycle operation" in
 let unused2 _ _ = failwith "unrelated lifecycle operation" in
 let ops : (unit,int,int,unit) Prog.effects = {
  process=unused;thread=unused;threads=unused;write_threads=unused2;
  alive=unused2;pending=unused2;interrupt=unused;
  translate=(fun address -> require(address=4096);at "translate";8192);
  waiters=(fun address -> require(address=8192);at "read";!table);
  futex_remove=(fun address -> require(address=8192);at "remove";table:=None);
  futex_store=(fun address rest -> require(address=8192);at "store";table:=Some rest);
  wake=(fun waiter -> at "wake";if fail_at=Some !emitted then raise fault;
                       incr emitted; wakes:=waiter :: !wakes);
  write32=unused2;clear_vfork=unused;with_translation=unused2;status=unused2;
  close_descriptors=unused;reset_descriptors=unused;release_maps=unused;
  leave_images=unused;drop_space=unused;processes=unused;parent=unused2;
  init_pid=unused;init_exit=unused;find_process=unused;sigaction=unused2;notify=unused } in
 let expected = if limit<=start then 0 else min count (limit-start) in
 let result=try Some(if start=0 then Prog.wake_waiters ops 4096 limit else
    Prog.perform ops (Prog.Lifecycle_futex_scan(8192,limit,start,List.rev initial,
                                               fun answer -> Prog.Lifecycle_done answer)))
   with error -> require(error==fault);None in
 let failed=match fail_at with Some at->at<expected|None->false in
 require(Option.is_none result=failed);
 let emitted=if failed then Option.get fail_at else expected in
 require(List.rev !wakes=List.init emitted (fun i->count-1-i));
 require(List.length !wakes<=max 0 limit);
 require(List.length(List.filter((=)"wake")!stages)<=expected);
 (match result with
 | Some final -> require(final=start+expected && final>=start);
   require(final<=max start limit);
   require(!table=(if expected=count then None else Some(List.init(count-expected)(fun i->i,i))))
 | None -> require(!table=Some initial));
 if start=0 then (match List.rev !stages with "translate"::"read"::_->()|_->require false)
let () =
 List.iter(fun length -> List.iter(run length)
  [min_int;min_int+1;-4096;-1;0;1;2;3;7;31;length-1;length;length+1;max_int-1;max_int])
  (List.init 257 Fun.id);
 List.iter(fun length -> List.iter(fun headroom->run ~start:(max_int-headroom) length max_int)
  [0;1;2;3;7;31]) [0;1;2;3;7;31;256];
 List.iter(fun at->run ~fail_at:(Some at) 8 5) [0;1;2;3;4;5];
 run 100000 max_int;
 Printf.printf "PASS: %d actual futex executor checks, signed limits/near-overflow counts, FIFO survivors, exact faults and partial wakes\n%!" !checked
