(* Byte-addressed rootfs reads. Cache, storage and native read boundaries are
   implemented by Blk_policy. *)
type t = Soma_owned_c2b239e7bb31625505a737f1620d26d256e366e4ea49daecde897e8c75b05676.t = {sector:int;size:int;read_sectors:int->Cstruct.t->unit Lwt.t;
 cache:(int,Cstruct.t)Hashtbl.t;mutable order:int list}
let chunk=Blk_policy.chunk
let max_cached=Blk_policy.max_cached
let v=Blk_policy.Storage.create
let load=Blk_policy.load_with Blk_policy.Storage.native
let iter=Blk_policy.iter
let read_string=Blk_policy.string_with Blk_policy.Storage.native
let read_into_guest=Blk_policy.guest_with Blk_policy.Storage.native
