(* Narrow primitive lifetimes and the original map/map-map/bind-map scopes. *)
module P=Pinbox_persistence
let seen_with split read()=match P.seen_start split with
 |P.Seen_map(path,next)->Lwt.map next(read path)
let remember_with split read write id=match P.remember_start split id with
 |P.Remember_maps(path,first,next)->
   let seen=Lwt.map first(read path)in
   Lwt.map(fun mine->match next mine with P.Remember_done->()|P.Remember_write(path,data)->write path data)seen
let checkout_with read archive trim failure id=
 let trim_done=function P.Checkout_trim(directory,files)->trim directory,files in
 let complete=function
 |P.Checkout_bad message->raise(failure message)
 |P.Checkout_unpack(text,next)->trim_done(next(archive text))
 in
 let tar=function P.Checkout_tar(path,next)->Lwt.map(fun value->complete(next value))(read path)in
 match P.checkout_start id with
 |P.Checkout_directory(path,next)->Lwt.bind(read path)(fun value->tar(next value))
