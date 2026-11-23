module V=Vfs
exception Fault
let context=Lwt.new_key()
let events=ref [] and calls=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let hook=ref(fun _->())and state=ref(fun()->"")
let emit text=events:=(Printf.sprintf"%d:%s:%s"(Option.value~default:(-1)(Lwt.get context))text((!state)()))::!events;
 let n= !calls in incr calls;if Some n= !fault then(!inject)();(!hook)text
let reset()=events:=[];calls:=0;fault:=None;hook:=(fun _->());state:=(fun()->"")
let read:(V.node->string Lwt.t)ref=ref(fun node->V.read_string node)
module Observed_vfs=struct
 include Vfs
 let lookup ~follow ~cwd root=emit(Printf.sprintf"lookup:%b:%s:%s"follow cwd root);V.lookup ~follow ~cwd root
 let size node=emit("size:"^string_of_int node.V.ino);V.size node
 let read_string node=(!read)node
end
module Hashtbl=struct
 include Hashtbl
 let fold callback table before=emit"fold.begin";let result=Hashtbl.fold(fun key node acc->emit("fold.key:"^key);callback key node acc)table before in emit"fold.end";result
 let find table name=emit("find:"^name);Hashtbl.find table name
end
module String=struct
 include String
 let compare a b=emit("compare:"^a^":"^b);String.compare a b
 let length text=let size=String.length text in emit("length:"^string_of_int size);size
end
module List=struct include List let sort compare names=emit"sort";List.sort compare names end
let print value=emit("print:"^string_of_int value);string_of_int value
let encode fields=emit("encode:"^string_of_int(List.length fields));Workspace_protocol_adapter.encode fields
