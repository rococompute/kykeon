(* Socket send/bind bodies from 82a90ef. Network and randomness are
   instrumented primitives; the original queueing and callback code remains. *)
open Lwt.Infix
exception Fault
let events = ref []
let failure = ref None
let index = ref 0
let emit label data =
  events := (label,data)::!events;
  let i = !index in incr index; if Some i = !failure then raise Fault
let ints xs = String.concat "," (List.map string_of_int xs)
module Queue = struct
  include Stdlib.Queue
  let add (ip,port,data) q = emit ("enqueue:"^ip^":"^string_of_int port) data; add (ip,port,data) q
end
let randoms = ref []
module Mirage_crypto_rng = struct
  let generate size =
    let value = match !randoms with v::_->v|[]->0 in
    emit "random" (ints [size;value]);
    randoms := (match !randoms with _::rest->rest|[]->[]);
    String.make size (Char.chr value)
end
type flow = {write : string -> (unit,string) result Lwt.t}
module Net = struct
  type t = {udp_send : src_port:int -> string -> int -> string -> unit Lwt.t;
    udp_listen : int -> (string -> int -> string -> unit) -> unit}
  let stack : t option ref = ref None
  let allowed = ref (fun _ _->true)
end
type sock = {stype:int;mutable peer:(string*int) option;mutable lport:int;
 mutable serr:int;mutable connecting:bool;flow:flow option;mutable eof:bool;
 mutable wq:unit Lwt.t;udpq:(string*int*string) Queue.t;mutable sgen:int}
let eperm=1 and eagain=11 and epipe=32
let notify () = emit "notify" ""
let rec sock_send th k o s dest =
  let len = String.length s in
  if k.stype = 2 then
    match (dest, k.peer, !Net.stack) with
    | Some (ip, port), _, Some net | None, Some (ip, port), Some net ->
        if not (!Net.allowed ip port) then Lwt.return (-eperm)
        else begin
          sock_bind_udp k net;
          Lwt.async (fun () -> net.udp_send ~src_port:k.lport ip port s);
          Lwt.return len
        end
    | _, _, None -> Lwt.return (-101 (* ENETUNREACH *))
    | None, None, _ -> Lwt.return (-89 (* EDESTADDRREQ *))
  else
    match k.flow with
    | None -> if k.serr <> 0 then (let e = k.serr in k.serr <- 0; Lwt.return (-e)) else if k.connecting then Lwt.return (-eagain) else Lwt.return (-epipe)
    | Some f ->
        if k.eof then Lwt.return (-epipe)
        else begin
          (* queue behind earlier writes; report success immediately *)
          k.wq <- Lwt.bind k.wq (fun () ->
            f.write s >|= function Ok () -> () | Error _ -> k.serr <- 104 (* ECONNRESET *); k.eof <- true; notify ());
          Lwt.return len
        end

and sock_bind_udp k (net : Net.t) =
  if k.lport = 0 then begin
    k.lport <- 32768 + (Char.code (Mirage_crypto_rng.generate 1).[0] lsl 6) + (Char.code (Mirage_crypto_rng.generate 1).[0] land 63);
    net.udp_listen k.lport (fun ip port data -> Queue.add (ip, port, data) k.udpq; k.sgen <- k.sgen + 1; notify ())
  end

