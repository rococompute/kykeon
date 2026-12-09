module Members = struct
  module Table = Ephemeron.K1.Make (Browser_process_key)
  type key = Browser_process_key.t
  type 'a t = { table : 'a Table.t; slots : (key, 'a) Ephemeron.K1.t option array }

  let create capacity = { table = Table.create capacity; slots = Array.make 16 None }
  let index key = Browser_process_key.hash key land 15

  let register update t key value =
    let i = index key in
    let cached = Some (Ephemeron.K1.make key value) in
    t.slots.(i) <- None;
    update t.table key value;
    t.slots.(i) <- cached

  let add t = register Table.add t
  let replace t = register Table.replace t

  let find_opt t key =
    match t.slots.(index key) with
    | Some cell ->
        (match Ephemeron.K1.query cell key with
         | Some _ as value -> value
         | None -> Table.find_opt t.table key)
    | None -> Table.find_opt t.table key

  let mem t key = Table.mem t.table key
end
