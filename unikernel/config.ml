(* kykeon: a coding-agent CLI running inside a MirageOS unikernel.
   The agent binary and its dummy filesystem come from a tar image on the
   "rootfs" block device; the Linux personality lives in ./lx. *)
open Mirage

let main =
  let packages =
    [ package "lwt"; package "cstruct"; package "fmt"; package "logs";
      package "mirage-crypto-rng"; package "mirage-crypto-rng-mirage";
      package "cmdliner"; package "duration"; package "tcpip"; package "ipaddr" ]
  in
  main ~packages ~local_libs:[ "lx" ] "Unikernel.Main" (block @-> stackv4v6 @-> job)

(* Guest code runs only in solo5 user memory, the one region of the VM that
   may be both written and executed. The agents' non-PIE Linux executables
   are linked at 0x400000 or 0x1000000 and run on the identity map, so the
   region is fixed at [2 MiB, 3 GiB - 1 MiB) and the unikernel is linked above
   it, at 3 GiB. Run with --mem=4096. *)
let () =
  register "agent"
    ~user_memory:[ user_memory ~address:0x200000 ~size:0xbfd00000 "guest" ]
    ~text_start:0xc0000000
    [ main $ block_of_file "rootfs" $ generic_stackv4v6 default_network ]
