module Measure (L : module type of Lwt) = struct
  module S = L.Private.Sequence_associated_storage
  let keys = Array.init 5 (fun _ -> L.new_key ())
  let storage =
    let state = ref S.empty_storage in
    for i = 0 to 3 do state := S.modify_storage keys.(i) (Some i) !state done;
    !state
  let run label mode round =
    let sum = ref 0 and expected = ref 0 in
    Gc.minor ();
    let before = Gc.minor_words () in
    let start = Sys.time () in
    for i = 0 to 131071 do
      let key =
        if mode = "miss" || (mode = "mixed" && i mod 128 = 0) then 4
        else i land 3 in
      (match S.get_from_storage keys.(key) storage with
       | None -> () | Some x -> sum := !sum + x + 1);
      if key <> 4 then expected := !expected + key + 1
    done;
    let elapsed = Sys.time () -. start in
    let words = Gc.minor_words () -. before in
    assert (!sum = !expected);
    Printf.printf "%d,%s,%s,%d,%.9f,%.0f\n" round label mode 131072 elapsed words
end
module B = Measure(Base_lwt)
module C = Measure(Front_lwt)
let () =
  print_endline "round,case,lookups,calls,cpu_seconds,minor_words";
  for i = 0 to 15 do
    List.iter (fun m -> if i mod 2=0 then (B.run "baseline" m i; C.run "candidate" m i)
                        else (C.run "candidate" m i; B.run "baseline" m i))
      ["hit"; "mixed"; "miss"]
  done
