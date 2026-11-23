module Raw=Cmd
exception Injected of int
let events:(string*string*int option)list ref=ref[]
let keys:string list ref=ref[]
let calls=ref 0
let fault=ref max_int
let labels:string list option ref=ref None
let raised:exn option ref=ref None
let during:(unit->unit)ref=ref(fun()->())
let observe name key default=
 incr calls;events:=(name,key,default)::!events;keys:=key::!keys;
 (!during)();
 if !calls = !fault then(let error=Injected !calls in raised:=Some error;raise error)
module Cmd=struct
 include Cmd
 let has opts key=observe"has"key None;Raw.has opts key
 let int_value opts key ~default=observe"int"key(Some default);Raw.int_value opts key ~default
 let values opts key=observe"values"key None;match !labels with Some labels->labels|None->Raw.values opts key
end
let reset()=events:=[];keys:=[];calls:=0;fault:=max_int;labels:=None;raised:=None;during:=(fun()->())
