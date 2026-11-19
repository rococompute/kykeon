(* mirage-agents: a coding-agent CLI running inside a MirageOS unikernel.
   The agent binary and its dummy filesystem come from a tar image on the
   "rootfs" block device; the Linux personality lives in ./lx. *)
open Mirage

let main =
  let packages =
    [ package "lwt"; package "cstruct"; package "fmt"; package "logs";
      package "mirage-crypto-rng"; package "mirage-crypto-rng-mirage";
      package "cmdliner"; package "duration" ]
  in
  main ~packages ~local_libs:[ "lx" ] "Unikernel.Main" (block @-> job)

let () = register "agent" [ main $ block_of_file "rootfs" ]
