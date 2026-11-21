(* test fake: the rootfs disk is never attached *)
type t = unit
let read_string () _ _ = Lwt.return ""
let read_into_guest () _ _ _ = Lwt.return_unit
