(* Host tests attach an in-memory device only when they need to observe reads. *)
type t = {
  mutable size : int;
  read : int -> int -> string Lwt.t;
}

let read_string device offset count = device.read offset count
let read_into_guest _ _ _ _ = Lwt.return_unit
