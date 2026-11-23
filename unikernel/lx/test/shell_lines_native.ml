(* Offline native collection/string/provider boundaries shared by raw arms and
   extracted production glue; complete-Shell pooling is checked separately. *)
include Lwt.Infix
module Command=Shell_command
exception Injected of int
let context=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and fault=ref None and failure=ref(Injected 0)
let hook=ref(fun(_ : string)->())
let emit text=events:=(Option.value~default:(-1)(Lwt.get context),text)::!events;let n= !ordinal in incr ordinal;if Some n= !fault then raise !failure;(!hook)text
let row_capture=ref false
let appended:(string*string*string)list ref=ref[]and formatted:(int*string*string)list ref=ref[]
let show=String.escaped
let ( ^ )left right=emit(Stdlib.String.concat":"["append";show left;show right]);let result=Stdlib.(left^right)in
 if !row_capture then appended:=(left,right,result)::!appended;result
let ( <> )left right=
 let a=Obj.repr left and b=Obj.repr right in
 if Obj.is_block a&&Obj.tag a=Obj.string_tag&&Obj.is_block b&&Obj.tag b=Obj.string_tag then emit(Stdlib.String.concat":"["nonempty";show(Obj.obj a);show(Obj.obj b)]);
 Stdlib.(left<>right)
module String=struct include String
 let get text index=emit(Stdlib.Printf.sprintf"get:%d:%s"index(show text));String.get text index
 let concat separator items=emit(Stdlib.Printf.sprintf"concat:%s:%d"(show separator)(List.length items));String.concat separator items
end
module List=struct include List
 let filter predicate args=emit"filter";List.filter predicate args
 let mapi each lines=emit(Stdlib.Printf.sprintf"mapi:%d"(List.length lines));List.mapi each lines
 let init count each=emit(Stdlib.Printf.sprintf"init:%d"count);List.init count each
end
module Cmd=struct include Cmd
 let lines text=emit(Stdlib.String.concat":"["lines";show text]);Cmd.lines text
end
module Printf=struct include Printf
 let sprintf format index text=emit(Stdlib.Printf.sprintf"render:%d:%s"index(show text));let result=Printf.sprintf format index text in
 if !row_capture then formatted:=(index,text,result)::!formatted;result
end
type io={token:bytes}
type out={o:string->unit Lwt.t;e:string->unit Lwt.t}
let read_impl:(io->string->(string,string)result Lwt.t)ref=ref(fun _ _->Lwt.return(Ok""))
let read_path io path=emit(Stdlib.String.concat":"["read";show path]);(!read_impl)io path
let reset()=events:=[];ordinal:=0;fault:=None;failure:=Injected 0;hook:=(fun _->());row_capture:=false;appended:=[];formatted:=[];read_impl:=(fun _ _->Lwt.return(Ok""))
