(* Primitive hooks only. Harness errors are never program observations. *)
exception Fault of int
exception Driver_failure of string
let events=ref[]
let remaining=ref None
let mutation=ref(fun(_ : string)->())
let event label=
 events:=label::!events;
 !mutation label;
 match !remaining with None->()|Some 0->raise(Fault 42)|Some n->remaining:=Some(n-1)
let reset()=events:=[];remaining:=None;mutation:=(fun _->())
module Process=struct type state={proc_pid:int} end
module Vfs=struct type node={mutable ino:int} end
type proc={mutable process_state:Process.state;fds:(int,(unit->unit))Stdlib.Hashtbl.t}
module Hashtbl=struct
 include Stdlib.Hashtbl
 let find_opt table key=event("find:"^string_of_int key);find_opt table key
 let replace table key value=event("replace:"^string_of_int key);replace table key value
 let fold callback table initial=
  event"fold";
  fold(fun key value acc->event("fold.item:"^string_of_int key);callback key value acc)table initial
end
let shared_maps:(int,(int*int*int)list)Stdlib.Hashtbl.t=Stdlib.Hashtbl.create 8
module Mirage_sleep=struct
 let result=ref Lwt.return_unit
 let ns n=event("sleep:"^Int64.to_string n);!result
end
module Log=struct
 type formatter={format:'a.('a,unit,string,unit)format4->'a}
 let callbacks:((formatter->unit))list ref=ref[]
 let messages=ref[]
 let collect={format=(fun format->Printf.ksprintf(fun text->messages:=text::!messages)format)}
 let info callback=event"log";callbacks:=(fun m->callback m.format)::!callbacks
 let invoke()=List.iter(fun callback->callback collect)!callbacks
end
let trace=ref false
let ebadf=9
let get_fd p key=event("fd:"^string_of_int key);Stdlib.Hashtbl.find_opt p.fds key
let ret value=event("return:"^string_of_int value);Lwt.return value
module Mapping=struct
 type plan={shared:((int*int)*int)list;address:int;length:int}
 let last:plan option ref=ref None
 let munmap shared address length=
  event(Printf.sprintf"plan:%d:%d"address length);
  let plan={shared;address;length}in last:=Some plan;plan
end
let captured_process:proc option ref=ref None
let mapping_effects p=event"effects";captured_process:=Some p;p
module Mapping_runtime=struct
 let result=ref(Lwt.return 0)
 let last:Mapping.plan option ref=ref None
 let perform p plan=event("perform:"^string_of_int p.process_state.Process.proc_pid);last:=Some plan;!result
end
