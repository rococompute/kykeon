(* Compare the production interpreter with the complete original signal
   implementation, including register/memory/state order and partial faults. *)
module S = Kernel_signal
module R = Ocaml_kernel_signal_reference
module G = R.Guest
module Frozen = Kernel_signal_adapter.Make(G)
let memory = {
 S.get_register=G.get;set_register=G.set;get_u32=G.get_u32;get_u64=G.get_u64;
 memset=G.memset;set_u32=G.set_u32;set_u64=G.set_u64;memmove=G.memmove;
}
type scenario = {
  number : int; raw : string option; flags : int; mask : int;
  stack : int; alternate : int * int * int; pending : int list; corrupt_magic : bool;
}
let raw_action handler flags restorer mask =
  let bytes = Bytes.create 32 in
  List.iteri (fun i value -> Bytes.set_int64_le bytes (8*i) (Int64.of_int value)) [handler;flags;restorer;mask];
  Bytes.to_string bytes
let model (th : R.thread) =
  let sp, flags, size = th.altstack in
  { S.context_address = th.ctx; current_mask = th.sigmask; alternate_sp = sp;
    alternate_flags = flags; alternate_size = size; return_pc = th.proc.sigreturn_pc }
let native (th : R.thread) =
  { S.context = th.ctx; lookup = R.lookup th.proc; set_mask = R.set_mask th;
    reset = R.remove_action th.proc; set_pending = R.set_pending th; exit = R.proc_exit th.proc }
let snapshot (th : R.thread) =
  Array.to_list G.registers, th.sigmask, th.pending,
  List.sort compare (Hashtbl.fold (fun number data acc -> (number,data)::acc) th.proc.sigact []),
  th.proc.exited, G.bytes (th.ctx+320) 512
let capture original mode failure scenario =
  G.events := []; G.index := 0; G.failure := None; Hashtbl.clear G.memory;
  Array.iteri (fun i _ -> G.registers.(i) <- (i * 0x1234567) lxor min_int) G.registers;
  G.registers.(31) <- scenario.stack;
  let ctx = 0x800000 in
  G.put (ctx+320) (String.init 512 (fun i -> Char.chr ((i*17+3) mod 256)));
  let proc = {R.sigact=Hashtbl.create 4; sigreturn_pc=0x9000; exited=None} in
  Option.iter (fun data -> Hashtbl.replace proc.sigact scenario.number data) scenario.raw;
  let th = {R.ctx; proc; altstack=scenario.alternate; sigmask=scenario.mask; pending=scenario.pending} in
  if mode = `Return then begin
    Hashtbl.replace proc.sigact scenario.number (raw_action 0x12000 scenario.flags 0x14000 0x100);
    assert (R.deliver th scenario.number ~code:(-6) ~addr:0x123);
    if scenario.corrupt_magic then G.store (G.registers.(31)+592) 0 4;
    G.put (ctx+320) (String.make 512 '\000')
  end;
  G.events := []; G.index := 0; G.failure := failure;
  let result = try
    let value = match mode, original with
    | `Deliver, true -> R.deliver th scenario.number ~code:(-6) ~addr:0x123
    | `Deliver, false -> S.deliver_to memory native model th scenario.number (-6) 0x123
    | `Return, true -> R.sigreturn th; true
    | `Return, false -> S.return_from memory native model th; true
    | `Pending, true -> R.deliver_pending th; true
    | `Pending, false -> S.deliver_queued memory native model (fun (thread : R.thread) -> thread.pending) th; true
    in Ok value
  with G.Fault -> Error `Fault | Invalid_argument text -> Error (`Invalid text)
  in result, List.rev !(G.events), snapshot th
let checked = ref 0
let check ?failure mode scenario =
  let expected = capture true mode failure scenario in
  let actual = capture false mode failure scenario in
  if expected <> actual then failwith (Printf.sprintf "signal behavior/effects differ: mode=%s signal=%d flags=%x"
    (match mode with `Deliver->"deliver"|`Return->"return"|`Pending->"pending") scenario.number scenario.flags);
  incr checked
let scenario number handler flags = {
  number; raw=Some(raw_action handler flags 0x14000 0x100); flags; mask=0x200;
  stack=0x100000; alternate=(0x200000,0,0x8000); pending=[number;17;number;9]; corrupt_magic=false;
}
let () =
  for bits = 0 to 15 do
    let flags = (if bits land 1<>0 then 0x08000000 else 0)
      lor (if bits land 2<>0 then 0x04000000 else 0)
      lor (if bits land 4<>0 then 0x40000000 else 0)
      lor (if bits land 8<>0 then 0x80000000 else 0) in
    List.iter (fun number -> List.iter (fun handler ->
      let input = scenario number handler flags in
      List.iter (fun mode -> check mode input; check mode {input with stack=0x200100};
        check mode {input with alternate=(0x200000,2,0); corrupt_magic=true}) [`Deliver;`Return;`Pending]
    ) [0;1;0x12000]) [-1;0;1;9;17;18;23;28;63;64]
  done;
  List.iter (fun raw -> List.iter (fun mode -> check mode {(scenario 2 0 0) with raw}) [`Deliver;`Pending])
    [None;Some "";Some "short";Some(String.make 24 'x')];
  let rng = Random.State.make [|0x5349474e;0x534f4d41|] in
  let word () = Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60) in
  for i = 1 to 2000 do
    let number = Random.State.int rng 70 - 3 and flags = word () in
    let raw = if i mod 7=0 then None else Some(raw_action (word ()) flags (word ()) (word ())) in
    let input = {(scenario number 0 flags) with raw; mask=word ();
      stack=(if i mod 8=0 then word () else 0x100000 + Random.State.int rng 128 * 16);
      alternate=(0x200000,Random.State.int rng 4,Random.State.int rng 65536);
      pending=List.init (Random.State.int rng 8) (fun _ -> Random.State.int rng 70-3);
      corrupt_magic=Random.State.bool rng} in
    List.iter (fun mode -> check mode input) [`Deliver;`Return;`Pending];
    if i <= 30 then List.iter (fun mode ->
      for failure=0 to 119 do check ~failure mode input done) [`Deliver;`Return;`Pending]
  done;
  Printf.printf "PASS: %d signal delivery/return/pending traces and final states match OCaml, including alternate stacks, SIMD copies and injected faults.\n" !checked

let () =
 let marker = Invalid_argument (String.make 256 'm') in
 let payload = Bytes.to_string (Bytes.make 4096 's') in
 let lookup number = if number = 9 then Some payload else raise marker in
 let ignore_value _ = () in
 let frozen = {Frozen.context=81;lookup;set_mask=ignore_value;reset=ignore_value;
   set_pending=ignore_value;exit=ignore_value} in
 let checked = {S.context=81;lookup;set_mask=ignore_value;reset=ignore_value;
   set_pending=ignore_value;exit=ignore_value} in
 let run execute =
  let resolve number = S.Signal_lookup (number,function
   | Some text -> S.Signal_done text | None -> failwith "signal lookup did not return payload") in
  let alias = execute (resolve 9) == payload in
  let exact = try ignore (execute (resolve 10)); false with error -> error == marker in
  alias,exact
 in
 if run (Frozen.perform frozen) <> (true,true) || run (S.perform memory checked) <> (true,true) then
  failwith "frozen signal lookup lost payload or exception identity";
 print_endline "PASS: exact frozen signal lookup payload and provider exception identities."

let () =
  let module O = Kernel_proc_layout.Layout in
  let proc : O.proc =
    { process_state = Kernel_process.initial 17 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let thread : O.thread =
    { tid=19; proc; ctx=0x8000; clear_tid=0; alive=true; sigmask=0; altstack=(0,0,0);
      pending=[15;17]; interrupt=None } in
  let exits = ref [] in
  let effects = Kernel_signal_provider.for_thread (fun owner status ->
    assert (owner == proc);
    exits := status :: !exits) in
  let deliver, (_, queued) =
    Kernel_signal_provider.signal_api memory effects Kernel_signal_provider.snapshot in
  assert (not (deliver thread 15 0 0));
  queued thread;
  assert (!exits = [15] && thread.pending = [17]);
  queued thread;
  assert (!exits = [15] && thread.pending = []);
  print_endline "PASS: checked signal entry points use the live pending queue, mask and process owner."
