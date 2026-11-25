open Kernel_proc_layout.Layout
module Process = Kernel_process

let pending = ref []
let messages = ref []
let calls = ref 0
let accept = ref true
let logger_fault = ref None
let scope : int Lwt.key = Lwt.new_key ()

module Log = struct
  let info body =
    incr calls;
    (match !logger_fault with Some error -> raise error | None -> ());
    if !accept then
      pending := (fun () -> body (fun ?header:_ ?tags:_ format ->
        Format.kasprintf (fun value -> messages := (value,Lwt.get scope) :: !messages) format)) :: !pending
end

let select shared private_ = shared,private_
let image_logs =
  select
