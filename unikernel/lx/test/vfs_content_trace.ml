open Lwt.Infix
exception Fault
exception Allocation_failure
let context=Lwt.new_key()
let events=ref [] and calls=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let on_event=ref(fun _->())
let buffers:(bytes*int)list ref=ref []
let id buffer=match List.find_opt(fun(old,_)->old==buffer)!buffers with Some(_,id)->id|None->let id=List.length !buffers in buffers:=(buffer,id)::!buffers;id
let reset()=events:=[];calls:=0;fault:=None;buffers:=[];on_event:=(fun _->())
let emit text=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))text)::!events;
 let n= !calls in incr calls;if Some n= !fault then (!inject)();(!on_event)text
let read_string:(int->int->string Lwt.t)ref=ref(fun _ _->Lwt.return "")
let read_guest:(int->int->int->unit Lwt.t)ref=ref(fun _ _ _->Lwt.return_unit)
module Bytes=struct
 include Bytes
 let length b=emit("length:"^string_of_int(id b));Bytes.length b
 let of_string text=emit("of-string:"^text);Bytes.of_string text
 let sub_string b off size=emit(Printf.sprintf"substring:%d:%d:%d"(id b)off size);Bytes.sub_string b off size
 let make size byte=emit(Printf.sprintf"make:%d:%d"size(Char.code byte));
  (* Model an allocation failure for unsafe test sizes, without allocating
     gigabytes. Production uses unchanged Bytes.make with no such guard. *)
  if size>1024*1024 then raise Allocation_failure else Bytes.make size byte
 let fill b off size byte=emit(Printf.sprintf"fill:%d:%d:%d:%d"(id b)off size(Char.code byte));Bytes.fill b off size byte
 let blit src soff dst doff size=emit(Printf.sprintf"blit:%d:%d:%d:%d:%d"(id src)soff(id dst)doff size);Bytes.blit src soff dst doff size
end
let string_length text=emit("string-length:"^text);String.length text
module Blk=struct type t=unit let read_string()off size=(!read_string)off size let read_into_guest()off size address=(!read_guest)off size address end
module Guest=struct let poke_sub address buffer off size=emit(Printf.sprintf"poke:%d:%d:%d:%d"address(id buffer)off size);ignore(Bytes.sub_string buffer off size)end
