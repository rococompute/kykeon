type g = unit
let provider : (int -> string) ref = ref (fun _ -> assert false)
let generate ?g:_ length = !provider length
