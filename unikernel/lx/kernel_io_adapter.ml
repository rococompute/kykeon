(* Execute Soma's I/O requests using production primitives. The same
   interpreter is exercised with instrumented runtimes in host tests. *)
open Lwt.Infix
module Make (Memory : sig
  val memset : int -> int -> int -> unit
  val poke : int -> string -> unit
  val set_u64 : int -> int -> unit
end) = struct
  type effects = {
    read_file : int -> int -> int Lwt.t;
    write_file : int -> string -> int Lwt.t;
    position : unit -> int;
    file_size : unit -> int;
    shared : unit -> bool;
    mirror : int -> string -> unit;
    set : Kernel_io.io_field -> int -> unit;
    random : int -> string;
    tty_read : int -> string;
    tty_write : string -> unit;
    buffer_sub : int -> int -> string;
    buffer_clear : unit -> unit;
    buffer_add : string -> unit;
    take_datagram : unit -> string option;
    send : string -> int Lwt.t;
    clock : unit -> int;
    notify : unit -> unit;
    wait : int -> bool Lwt.t;
    retry : unit -> int Lwt.t;
  }
  let rec perform e = function
    | Kernel_io.Io_done result -> Lwt.return result
    | Kernel_io.Io_retry -> e.retry ()
    | Kernel_io.Io_read_file (address, length, next) -> e.read_file address length >>= fun result -> perform e (next result)
    | Kernel_io.Io_write_file (position, data, next) -> e.write_file position data >>= fun result -> perform e (next result)
    | Kernel_io.Io_get_position next -> perform e (next (e.position ()))
    | Kernel_io.Io_file_size next -> perform e (next (e.file_size ()))
    | Kernel_io.Io_shared next -> perform e (next (e.shared ()))
    | Kernel_io.Io_mirror (position, data, next) -> e.mirror position data; perform e next
    | Kernel_io.Io_set (field, value, next) -> e.set field value; perform e next
    | Kernel_io.Io_zero_memory (address, length, next) -> Memory.memset address 0 length; perform e next
    | Kernel_io.Io_poke (address, data, next) -> Memory.poke address data; perform e next
    | Kernel_io.Io_store64 (address, value, next) -> Memory.set_u64 address value; perform e next
    | Kernel_io.Io_random_bytes (length, next) -> perform e (next (e.random length))
    | Kernel_io.Io_tty_read (length, next) -> perform e (next (e.tty_read length))
    | Kernel_io.Io_tty_write (data, next) -> e.tty_write data; perform e next
    | Kernel_io.Io_buffer_sub (offset, length, next) -> perform e (next (e.buffer_sub offset length))
    | Kernel_io.Io_buffer_clear next -> e.buffer_clear (); perform e next
    | Kernel_io.Io_buffer_add (data, next) -> e.buffer_add data; perform e next
    | Kernel_io.Io_slice (data, offset, length, next) -> perform e (next (String.sub data offset length))
    | Kernel_io.Io_decode64 (data, next) -> perform e (next (Int64.to_int (String.get_int64_le data 0)))
    | Kernel_io.Io_take_datagram next -> perform e (next (e.take_datagram ()))
    | Kernel_io.Io_send data -> e.send data
    | Kernel_io.Io_clock next -> perform e (next (e.clock ()))
    | Kernel_io.Io_notify next -> e.notify (); perform e next
    | Kernel_io.Io_wait (deadline, next) -> e.wait deadline >>= fun success -> perform e (next success)
end
