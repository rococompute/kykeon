(* Only primitive hooks. Canonical nominal process states are never converted. *)
module Canonical=Kernel_process
module Memory=Kernel_memory
module Guest=struct type ctx=int ref type space=unit ref end
type fd=int ref
exception Fault of int
exception Driver_failure of string
let next_pid=ref 1
let events=ref[]
let remaining=ref None
let mutation=ref(fun(_ : string)->())
let created_tables:Obj.t list ref=ref[]
let last_state:Obj.t option ref=ref None
let event text=
 Stdlib.(events:=text::!events);
 Stdlib.(!mutation)text;
 match Stdlib.(!remaining)with None->()|Some 0->raise(Fault 17)|Some n->Stdlib.(remaining:=Some(n-1))
let table_id table=
 let rec find index=function []->(-1)|given::rest->if given==Obj.repr table then index else find(index+1)rest in
 find 0 Stdlib.(!created_tables)
module Process=struct
 include Canonical
 let next_identifier value=event("identifier:"^string_of_int value);let result=Canonical.next_identifier value in event"identifier.done";result
 let initial identifier parent descriptors signals=
  event(Printf.sprintf"initial:%d:parent=%s:fd=%d:sig=%d"identifier(match parent with None->"none"|Some state->string_of_int state.proc_pid)(table_id descriptors)(table_id signals));
  let state=Canonical.initial identifier parent descriptors signals in
  Stdlib.(last_state:=Some(Obj.repr state));event"initial.done";state
 let with_threads state threads=event"threads.update";let state=Canonical.with_threads state threads in event"threads.updated";state
end
