(* Scheduling network operations is native; policy and callback updates are
   Soma actions. This interpreter is also used by instrumented host tests. *)
type effects = {
  allowed : string -> int -> bool;
  random_byte : unit -> int;
  port : unit -> int;
  set : Kernel_transport.transport_field -> int -> unit;
  listen : int -> unit;
  send : int -> string -> int -> string -> unit;
  queue_write : string -> (bool -> unit) -> unit;
  enqueue : string -> int -> string -> unit;
  notify : unit -> unit;
}
let rec perform : type a. effects -> a Kernel_transport.transport_action -> a = fun e -> function
  | Kernel_transport.Transport_done value -> value
  | Kernel_transport.Transport_allowed (ip, port, next) -> perform e (next (e.allowed ip port))
  | Kernel_transport.Transport_random_byte next -> perform e (next (e.random_byte ()))
  | Kernel_transport.Transport_get_port next -> perform e (next (e.port ()))
  | Kernel_transport.Transport_set (field, value, next) -> e.set field value; perform e next
  | Kernel_transport.Transport_listen (port, next) -> e.listen port; perform e next
  | Kernel_transport.Transport_send (source_port, ip, port, data, next) -> e.send source_port ip port data; perform e next
  | Kernel_transport.Transport_queue_write (data, complete, next) ->
      e.queue_write data (fun success -> perform e (complete success)); perform e next
  | Kernel_transport.Transport_enqueue (ip, port, data, next) -> e.enqueue ip port data; perform e next
  | Kernel_transport.Transport_notify next -> e.notify (); perform e next
