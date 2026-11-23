open Lwt.Infix
exception Fault
let context=Lwt.new_key()
let enabled=ref true
let events=ref []and calls=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let hook=ref(fun _->())and state=ref(fun()->"")
let emit text=if !enabled then begin events:=(Printf.sprintf"%d:%s:%s"(Option.value~default:(-1)(Lwt.get context))text((!state)()))::!events;
 let n= !calls in incr calls;if Some n= !fault then(!inject)();(!hook)text end
let last_decoded:string list option ref=ref None
let last_header:string option ref=ref None
let track_slices=ref false
let slices:string Weak.t list ref=ref []
let reset()=last_decoded:=None;last_header:=None;track_slices:=false;slices:=[];enabled:=true;events:=[];calls:=0;fault:=None;hook:=(fun _->());state:=(fun()->"")
type workspace={mutable host:string;mutable port:int;mutable token:string;mutable root:string;lock:Lwt_mutex.t;marker:bytes}
type flow={mutable read:unit->[ `Data of string|`Eof|`Error of string]Lwt.t;
 mutable write:string->(unit,string)result Lwt.t;mutable close:unit->unit Lwt.t}
type stack={connect:string->int->(flow,string)result Lwt.t;marker:bytes}
module Net=struct let allowed:(string->int->bool)ref=ref(fun _ _->true)let stack:stack option ref=ref None end
module Buffer=struct
 include Buffer
 let create n=emit("buffer:"^string_of_int n);Buffer.create n
 let contents b=emit"contents";Buffer.contents b
end
module String=struct
 include String
 let length s=let n=String.length s in emit("length:"^string_of_int n);n
 let sub s off len=emit(Printf.sprintf"substring:%d:%d:%d"(String.length s)off len);let result=String.sub s off len in
  if off=0 && len=4 then last_header:=Some result;
  if !track_slices && len>1024*1024 then begin let weak=Weak.create 1 in Weak.set weak 0(Some result);slices:=weak::!slices end;
  result
end
module Char=struct include Char let code byte=emit("code:"^string_of_int(Char.code byte));Char.code byte end
let encode fields=emit("encode:"^string_of_int(List.length fields));Workspace_protocol_adapter.encode fields
let decode text=emit("decode:"^string_of_int(String.length text));let fields=Workspace_protocol_adapter.decode text in last_decoded:=Some fields;fields
let put_int b n=emit("put:"^string_of_int n);Workspace_protocol_adapter.put_int b n
