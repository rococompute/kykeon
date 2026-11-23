(* Byte-addressed rootfs reads. Cache and loop policy is checked Source;
   device storage, native buffers and Guest writes remain explicit bridges. *)
type t=Blk_policy_adapter.t={sector:int;size:int;read_sectors:int->Cstruct.t->unit Lwt.t;
 cache:(int,Cstruct.t)Hashtbl.t;mutable order:int list}
let chunk=Blk_policy.chunk
let max_cached=Blk_policy.max_cached
let v=Blk_policy_adapter.create
let load=Blk_policy_adapter.load
let iter=Blk_policy_adapter.iter
let read_string=Blk_policy_adapter.read_string
let read_into_guest=Blk_policy_adapter.read_into_guest
