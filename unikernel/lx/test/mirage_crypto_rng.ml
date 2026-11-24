let provider : (int -> string) ref = ref (fun _ -> assert false)
let generate length = !provider length
