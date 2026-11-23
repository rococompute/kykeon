let procs:(int,proc)Stdlib.Hashtbl.t=Stdlib.Hashtbl.create 16
module Hashtbl=struct
 include Stdlib.Hashtbl
 let create ?random capacity=
  event("table:"^string_of_int capacity);let table=Stdlib.Hashtbl.create ?random capacity in
  Stdlib.(created_tables:= !created_tables@[Obj.repr table]);event"table.created";table
 let replace table key value=
  if Obj.repr table!=Obj.repr procs then raise(Driver_failure"publication changed global table");
  event("register:"^string_of_int(Obj.magic key:int));Stdlib.Hashtbl.replace table key value;event"registered"
end
let (!)reference=event"counter.read";Stdlib.(!reference)
let (:=)reference value=event("counter.store:"^string_of_int value);Stdlib.(reference:=value);event"counter.stored"
