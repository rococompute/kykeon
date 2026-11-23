(* Shared executor for descriptor policies; table/storage/network operations
   are runtime primitives. No allocation-search fuel limit is introduced. *)
module D = Kernel_descriptor
type ('f,'o,'p,'s,'flow) effects = {
  arg : int -> int;
  lookup : int -> 'f option;
  required : int -> 'f;
  member : int -> bool;
  insert : int -> 'o -> bool -> unit;
  remove : int -> unit;
  object_of : 'f -> 'o;
  get_cloexec : 'f -> bool;
  set_cloexec : 'f -> bool -> unit;
  get : 'o -> D.object_field -> int;
  set : 'o -> D.object_field -> int -> unit;
  kind : 'o -> ('p,'s) D.descriptor_kind;
  pipe_get : 'p -> D.pipe_field -> int;
  pipe_set : 'p -> D.pipe_field -> int -> unit;
  flow : 's -> 'flow option;
  clear_flow : 's -> unit;
  async_close : 's -> 'flow -> unit;
  notify : unit -> unit;
  size : 'o -> int;
  clear_directory : 'o -> unit;
  write16 : int -> int -> unit;
  read32 : int -> int;
  write32 : int -> int -> unit;
  termios_out : 'o -> int -> int -> unit;
  termios_in : 'o -> int -> int -> unit;
  terminal_get : 'o -> D.terminal_field -> int;
  terminal_group : 'o -> int -> unit;
  terminal_resize : 'o -> int -> int -> unit;
  buffer_length : 'o -> int;
  keys : unit -> int list;
}
let rec perform : type f o p s flow a. (f,o,p,s,flow) effects -> (f,o,p,s,flow,a) D.descriptor_action -> a = fun e -> function
  | D.Descriptor_done value -> value
  | D.Descriptor_arg (index,next) -> perform e (next (e.arg index))
  | D.Descriptor_lookup (number,next) -> perform e (next (e.lookup number))
  | D.Descriptor_required (number,next) -> perform e (next (e.required number))
  | D.Descriptor_member (number,next) -> perform e (next (e.member number))
  | D.Descriptor_insert (number,obj,cloexec,next) -> e.insert number obj cloexec; perform e next
  | D.Descriptor_remove (number,next) -> e.remove number; perform e next
  | D.Descriptor_object (fd,next) -> perform e (next (e.object_of fd))
  | D.Descriptor_get_cloexec (fd,next) -> perform e (next (e.get_cloexec fd))
  | D.Descriptor_set_cloexec (fd,value,next) -> e.set_cloexec fd value; perform e next
  | D.Descriptor_get (obj,field,next) -> perform e (next (e.get obj field))
  | D.Descriptor_set (obj,field,value,next) -> e.set obj field value; perform e next
  | D.Descriptor_kind (obj,next) -> perform e (next (e.kind obj))
  | D.Descriptor_pipe_get (pipe,field,next) -> perform e (next (e.pipe_get pipe field))
  | D.Descriptor_pipe_set (pipe,field,value,next) -> e.pipe_set pipe field value; perform e next
  | D.Descriptor_flow (socket,next) -> perform e (next (e.flow socket))
  | D.Descriptor_clear_flow (socket,next) -> e.clear_flow socket; perform e next
  | D.Descriptor_async_close (socket,flow,next) -> e.async_close socket flow; perform e next
  | D.Descriptor_notify next -> e.notify (); perform e next
  | D.Descriptor_size (obj,next) -> perform e (next (e.size obj))
  | D.Descriptor_clear_directory (obj,next) -> e.clear_directory obj; perform e next
  | D.Descriptor_write16 (address,value,next) -> e.write16 address value; perform e next
  | D.Descriptor_keys next -> perform e (next (e.keys ()))
  | D.Descriptor_scan (number,next) -> perform e (D.scan_step number next)

  | D.Descriptor_read32 (address,next) -> perform e (next (e.read32 address))
  | D.Descriptor_write32 (address,value,next) -> e.write32 address value; perform e next
  | D.Descriptor_termios_out (obj,address,length,next) -> e.termios_out obj address length; perform e next
  | D.Descriptor_termios_in (obj,address,length,next) -> e.termios_in obj address length; perform e next
  | D.Descriptor_terminal_get (obj,field,next) -> perform e (next (e.terminal_get obj field))
  | D.Descriptor_terminal_group (obj,group,next) -> e.terminal_group obj group; perform e next
  | D.Descriptor_terminal_resize (obj,rows,columns,next) -> e.terminal_resize obj rows columns; perform e next
  | D.Descriptor_buffer_length (obj,next) -> perform e (next (e.buffer_length obj))
