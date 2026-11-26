module Tcp = struct module Keepalive = struct type t = unit end end
module Stack = struct
 module type V4V6 = sig
  type t
  module TCP : sig
   type t
   type flow
   type error
   type write_error
   val create_connection : ?keepalive:Tcp.Keepalive.t -> t -> Ipaddr.t * int -> (flow,error) result Lwt.t
   val read : flow -> ([`Data of Cstruct.t | `Eof],error) result Lwt.t
   val write : flow -> Cstruct.t -> (unit,write_error) result Lwt.t
   val close : flow -> unit Lwt.t
   val pp_error : Format.formatter -> error -> unit
   val pp_write_error : Format.formatter -> write_error -> unit
  end
  module UDP : sig
   type t
   type error
   val write : ?src:Ipaddr.t -> ?src_port:int -> ?ttl:int -> dst:Ipaddr.t -> dst_port:int -> t -> Cstruct.t -> (unit,error) result Lwt.t
   val listen : t -> port:int -> (src:Ipaddr.t -> dst:Ipaddr.t -> src_port:int -> Cstruct.t -> unit Lwt.t) -> unit
  end
  module IP : sig
   type t
   val configured_ips : t -> Ipaddr.Prefix.t list
  end
  val tcp : t -> TCP.t
  val udp : t -> UDP.t
  val ip : t -> IP.t
 end
end
