exception Fault of string
exception Harness_failure of string
let key:int Lwt.key=Lwt.new_key()
let events:(string*string list*int option)list ref=ref[]
let serial=ref 0
let fault=ref None
let observing=ref true
let expected_close:Obj.t option ref=ref None
let record name args=if !observing then begin
 events:=(name,args,Lwt.get key):: !events;let index= !serial in incr serial;
 if !fault=Some index then raise(Fault name)end
module Raw=Lwt
module Lwt=struct
 include Raw
 let async body=record "async"[];Raw.async body
 let catch body handler=record "catch"[];Raw.catch body handler
 let bind promise callback=
  let same=Option.fold~none:false~some:(fun expected->expected==Obj.repr callback)!expected_close in
  record "bind"[string_of_bool same];Raw.bind promise callback
 let map mapper promise=record "map"[];Raw.map mapper promise
end
