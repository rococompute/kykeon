module type Core = module type of Lwt
module Check (L : Core) = struct
  module S = L.Private.Sequence_associated_storage
  let run () =
    let ks = Array.init 12 (fun _ -> L.new_key ()) in
    let states = Array.make 25 (S.empty_storage, Array.make 12 None) in
    let rand = Random.State.make [|34214|] in
    for n = 1 to 20000 do
      let src = Random.State.int rand 25 and dst = Random.State.int rand 25 in
      let old, model = states.(src) in
      let k = Random.State.int rand 12 in
      let value = if Random.State.int rand 4=0 then None else Some (ref n) in
      let next = S.modify_storage ks.(k) value old in
      let snapshot = Array.copy model in
      snapshot.(k) <- value;
      states.(dst) <- next, snapshot;
      Array.iter (fun (m,a) -> Array.iteri (fun i x -> assert (S.get_from_storage ks.(i) m == x)) a) states
    done;
    let key = L.new_key () and key2 = L.new_key () in
    let promise,resolver = L.wait () in
    let captured = L.with_value key (Some "outer") (fun () ->
      let p = L.with_value key2 (Some 7) (fun () ->
        L.map (fun () -> L.get key, L.get key2) promise) in
      (try L.with_value key None (fun () -> failwith "test scope") with Failure _ -> ());
      assert (L.get key = Some "outer" && L.get key2 = None); p) in
    L.with_value key (Some "other") (fun () -> L.wakeup resolver ());
    assert (L.state captured = L.Return (Some "outer",Some 7));
    assert (L.get key=None && L.get key2=None)
end
module Baseline = Check(Base_lwt)
module Candidate = Check(Front_lwt)
let () = Baseline.run (); Candidate.run (); print_endline "Baseline and candidate passed 6,000,000 snapshot lookups each and the asynchronous scope checks."
