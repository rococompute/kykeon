(* Offline native scalar/provider boundaries for literal original command arms. *)
include Lwt.Infix
module Command=Shell_command
exception Injected of int
let context=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and fault=ref None and failure=ref(Injected 0)
let hook=ref(fun(_ : string)->())
let emit text=events:=(Option.value~default:(-1)(Lwt.get context),text)::!events;let at= !ordinal in incr ordinal;
 if Some at= !fault then raise !failure;(!hook)text
let float_boxes:Obj.t list ref=ref[]
let identify value=let object_=Obj.repr value in let rec find index=function
 |[]->float_boxes:= !float_boxes@[object_];index|other::tail->if object_==other then index else find(index+1)tail in find 0 !float_boxes
let floating value=Int64.to_string(Int64.bits_of_float value)^":"^string_of_int(identify value)
let ( +. )a b=emit("add:"^floating a^":"^floating b);Stdlib.(a+.b)
let ( *. )a b=emit("mul:"^floating a^":"^floating b);Stdlib.(a*.b)
let ( -. )a b=emit("sub:"^floating a^":"^floating b);Stdlib.(a-.b)
let ( /. )a b=emit("div:"^floating a^":"^floating b);Stdlib.(a/.b)
let float_of_string text=emit("parse:"^String.escaped text);Stdlib.float_of_string text
let int_of_float value=emit("int:"^floating value);Stdlib.int_of_float value
module Float=struct include Float
 let rem a b=emit("rem:"^floating a^":"^floating b);Float.rem a b
end
module String=struct include String
 let length text=emit("length:"^String.escaped text);String.length text
 let get text index=emit("get:"^string_of_int index^":"^String.escaped text);String.get text index
 let sub text start length=emit(Printf.sprintf"slice:%d:%d:%s"start length(String.escaped text));String.sub text start length
 let for_all predicate text=emit("all:"^String.escaped text);String.for_all predicate text
end
module List=struct include List
 let fold_left each initial args=emit("fold:"^floating initial);List.fold_left each initial args
end
let last_timer:int64 option ref=ref None
module Int64=struct include Int64
 let of_float value=emit("timer-convert:"^floating value);let result=Int64.of_float value in last_timer:=Some result;result
end
type io={token:bytes}
type out={o:string->unit Lwt.t;e:string->unit Lwt.t}
let command_impl:(io->string list->stdin:(unit->string Lwt.t)->out->int Lwt.t)ref=ref(fun _ _~stdin:_ _->Lwt.return 7)
let delegate io args~stdin out=emit("command:"^Stdlib.String.concat","args);(!command_impl)io args~stdin out
let sleep_impl:(int64->unit Lwt.t)ref=ref(fun _->Lwt.return_unit)
module Mirage_sleep=struct
 let ns ticks=emit("sleep:"^Int64.to_string ticks^":"^string_of_bool(match !last_timer with Some previous->previous==ticks|None->false));(!sleep_impl)ticks
end
module Vfs=struct let now=ref(fun()->0.)end
let reset()=events:=[];ordinal:=0;fault:=None;failure:=Injected 0;hook:=(fun _->());float_boxes:=[];last_timer:=None;
 command_impl:=(fun _ _~stdin:_ _->Lwt.return 7);sleep_impl:=(fun _->Lwt.return_unit);Vfs.now:=(fun()->0.)
