exception Fault
let on_event=ref(fun _->())
let events=ref [] and calls=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let tables:(Obj.t*int)list ref=ref []
let id table=let obj=Obj.repr table in match List.find_opt(fun(old,_)->old==obj)!tables with
 |Some(_,id)->id|None->let id=List.length !tables in tables:=(obj,id)::!tables;id
let reset()=events:=[];calls:=0;fault:=None;tables:=[];on_event:=(fun _->())
let emit text=events:=text::!events;let n= !calls in incr calls;if Some n= !fault then (!inject)();(!on_event)text
module Hashtbl=struct
 include Hashtbl
 let create capacity=emit("allocate:"^string_of_int capacity);Hashtbl.create capacity
 let find_opt table name=emit(Printf.sprintf"find:%d:%s"(id table)name);Hashtbl.find_opt table name
 let replace table name node=emit(Printf.sprintf"replace:%d:%s"(id table)name);Hashtbl.replace table name node
end
