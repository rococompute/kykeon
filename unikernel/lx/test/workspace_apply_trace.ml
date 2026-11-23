module V=Vfs
exception Fault
let events=ref [] and calls=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let hook=ref(fun _->())and state=ref(fun()->"")
let tables:(Obj.t*int)list ref=ref[]
let table_id table=let obj=Obj.repr table in match List.find_opt(fun(old,_)->old==obj)!tables with
 |Some(_,id)->id|None->let id=List.length !tables in tables:=(obj,id)::!tables;id
let fresh:V.node list ref=ref[]
let emit text=events:=(text^":"^(!state)())::!events;let n= !calls in incr calls;
 if Some n= !fault then(!inject)();(!hook)text
let reset()=events:=[];calls:=0;fault:=None;tables:=[];fresh:=[];hook:=(fun _->());state:=(fun()->"")
let kind_text=function V.Dir _->"dir"|V.File _->"file"|V.Symlink t->"link:"^t|V.Chr t->"chr:"^t|V.Builtin t->"builtin:"^t
module Hashtbl=struct
 include Hashtbl
 let create capacity=emit("allocate:"^string_of_int capacity);Hashtbl.create ~random:false capacity
 let find_opt table name=emit(Printf.sprintf"find:%d:%s"(table_id table)name);Hashtbl.find_opt table name
 let mem table name=emit(Printf.sprintf"member:%d:%s"(table_id table)name);Hashtbl.mem table name
 let add table name node=emit(Printf.sprintf"add:%d:%s:%d"(table_id table)name node.V.ino);Hashtbl.add table name node
 let remove table name=emit(Printf.sprintf"remove:%d:%s"(table_id table)name);Hashtbl.remove table name
 let fold callback table before=emit("fold.begin:"^string_of_int(table_id table));
  let result=Hashtbl.fold(fun key node acc->emit("fold.key:"^key);callback key node acc)table before in emit"fold.end";result
 let iter callback table=emit("iter.begin:"^string_of_int(table_id table));
  Hashtbl.iter(fun key node->emit("iter.key:"^key);callback key node)table;emit"iter.end"
end
module Observed_vfs=struct
 include Vfs
 let mk kind mode=emit(Printf.sprintf"make:%s:%d"(kind_text kind)mode);let node=V.mk kind mode in fresh:= !fresh@[node];node
 let new_file ~mode data=emit(Printf.sprintf"new-file:%d:%s"mode data);V.new_file ~mode data
 let lookup ~follow ~cwd root=emit(Printf.sprintf"lookup:%b:%s:%s"follow cwd root);V.lookup ~follow ~cwd root
 let install root node=emit(Printf.sprintf"install:%s:%d"root node.V.ino);V.install root node
 let add dir name node=emit(Printf.sprintf"vfs-add:%d:%s:%d"dir.V.ino name node.V.ino);V.add dir name node
 let entries node=emit("entries:"^string_of_int node.V.ino);V.entries node
end
let entries bytes=emit"parse";Workspace_protocol_adapter.entries bytes
let parts path=emit("parts:"^path);Workspace_protocol_adapter.parts path
