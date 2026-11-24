(* Storage, native buffers, guest writes and exact Lwt bind/map boundaries. *)
open Lwt.Infix
module P=Blk_policy
type t={sector:int;size:int;read_sectors:int->Cstruct.t->unit Lwt.t;
 cache:(int,Cstruct.t)Hashtbl.t;mutable order:int list}
type('t,'c,'b)operations={
 find:'t->int->'c option;size:'t->int;sector:'t->int;make:int->'c;
 read:'t->int->'c->unit Lwt.t;replace:'t->int->'c->unit;
 order:'t->int list;set_order:'t->int list->unit;remove:'t->int->unit;
 sub:'c->int->int->'c;poke:int->'c->unit;
 bytes:int->'b;blit:'c->int->'b->int->int->unit;text:'b->string}
let rec load_action ops=function
 |P.Load_done buffer->Lwt.return buffer
 |P.Load_find(device,index,next)->load_action ops(next(ops.find device index))
 |P.Load_size(device,next)->load_action ops(next(ops.size device))
 |P.Load_sector(device,next)->load_action ops(next(ops.sector device))
 |P.Load_make(size,next)->load_action ops(next(ops.make size))
 |P.Load_read(device,sector,buffer,next)->ops.read device sector buffer >>=fun()->load_action ops(next())
 |P.Load_replace(device,index,buffer,next)->ops.replace device index buffer;load_action ops next
 |P.Load_order(device,next)->load_action ops(next(ops.order device))
 |P.Load_set_order(device,order,next)->ops.set_order device order;load_action ops next
 |P.Load_remove(device,index,next)->ops.remove device index;load_action ops next
 |P.Load_remove_many(device,drop,next)->load_action ops(P.remove_step device drop next)
 |P.Load_division_by_zero->raise Division_by_zero
let load_with ops device index=load_action ops(P.load_start device index)
let rec unit_action ops=function
 |P.Unit_done->Lwt.return_unit
 |P.Unit_load(device,index,next)->load_with ops device index >>=fun buffer->unit_action ops(next buffer)
 |P.Unit_callback(callback,buffer,offset,size,destination,next)->ignore(callback buffer offset size destination);unit_action ops next
 |P.Unit_sector(device,next)->unit_action ops(next(ops.sector device))
 |P.Unit_make(size,next)->unit_action ops(next(ops.make size))
 |P.Unit_read(device,sector,buffer,next)->ops.read device sector buffer >>=fun()->unit_action ops next
 |P.Unit_sub(buffer,offset,size,next)->unit_action ops(next(ops.sub buffer offset size))
 |P.Unit_poke(address,buffer,next)->ops.poke address buffer;unit_action ops next
 |P.Unit_iter(device,offset,size,destination,callback)->unit_action ops(P.iter_step device offset size destination callback)
 |P.Unit_guest(device,offset,size,address)->unit_action ops(P.guest_step device offset size address)
 |P.Unit_division_by_zero->raise Division_by_zero
let iter_with ops device offset size callback=unit_action ops(P.iter_start device offset size callback)
let guest_with ops device offset size address=unit_action ops(P.guest_start device offset size address)
let rec string_action ops=function
 |P.String_make(size,next)->string_action ops(next(ops.bytes size))
 |P.String_map(device,offset,size,buffer)->
  Lwt.map(fun()->ops.text buffer)(iter_with ops device offset size(fun chunk start count destination->ops.blit chunk start buffer destination count))
let string_with ops device offset size=string_action ops(P.string_start device offset size)
let native={find=(fun device index->Hashtbl.find_opt device.cache index);
 size=(fun device->device.size);sector=(fun device->device.sector);make=Cstruct.create;
 read=(fun device index buffer->device.read_sectors index buffer);
 replace=(fun device index buffer->Hashtbl.replace device.cache index buffer);
 order=(fun device->device.order);set_order=(fun device order->device.order<-order);
 remove=(fun device index->Hashtbl.remove device.cache index);
 sub=Cstruct.sub;poke=Guest.poke_cstruct;bytes=Bytes.create;blit=Cstruct.blit_to_bytes;text=Bytes.unsafe_to_string}
let create ~sector ~size read_sectors={sector;size;read_sectors;cache=Hashtbl.create P.max_cached;order=[]}
let load device index=load_with native device index
let iter device offset size callback=iter_with native device offset size callback
let read_string device offset size=string_with native device offset size
let read_into_guest device offset size address=guest_with native device offset size address
