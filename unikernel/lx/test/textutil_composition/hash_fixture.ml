exception Fault of int
exception Driver_failure of string
let events=ref[]
let remaining=ref None
let maps=ref 0
let hook=ref(fun(_ : string)->())
let event phase=
 events:=phase::!events;!hook phase;
 match !remaining with None->()|Some 0->raise(Fault 42)|Some n->remaining:=Some(n-1)
module Native_list=List
module List=struct
 include Native_list
 let map f values=let stage= !maps in incr maps;event("map:"^string_of_int stage);Native_list.map f values
 let sort compare values=event"sort";Native_list.sort compare values
end
module Native_hashtbl=Hashtbl
module Hashtbl=struct include Native_hashtbl
 let hash value=event"hash";Native_hashtbl.hash value end
let compare first second=event"compare";Stdlib.compare first second
let reset()=events:=[];remaining:=None;maps:=0;hook:=(fun _->())
