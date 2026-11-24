(* The network as the Linux personality sees it: a mirage-tcpip stack,
   packaged as closures by the unikernel so that this library does not
   depend on the stack's functor.  Addresses are IPv4 dotted quads. *)

type flow = {
  read : unit -> [ `Data of string | `Eof | `Error of string ] Lwt.t;
  write : string -> (unit, string) result Lwt.t;
  close : unit -> unit Lwt.t;
}

type t = {
  connect : string -> int -> (flow, string) result Lwt.t;
  udp_send : src_port:int -> string -> int -> string -> unit Lwt.t;
  udp_listen : int -> (string -> int -> string -> unit) -> unit;
  local_ip : unit -> string;
}

let stack : t option ref = ref None

(* Which destinations the agent may reach, as decided inside the
   unikernel (solo5-vmnet --allow enforces the same on the host). *)
let allowed : (string -> int -> bool) ref = ref (fun _ _ -> true)
