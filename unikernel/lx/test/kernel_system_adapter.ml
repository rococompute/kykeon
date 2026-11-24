(* Exact native float scalar expressions, clocks, guest access and Lwt maps. *)
module P=Kernel_system
type 'f operations={arg:int->int;clock:unit->int;realtime_ns:unit->int;real:unit->'f;
 seconds:'f->int;micros:'f->int;timespec:int->int option;write_ts:int->int->unit;
 write64:int->int->unit;write32:int->int->unit;zero:int->int->int->unit;
 free:unit->int;random:int->string;poke:int->string->unit;uname:int->unit;
 wait:int->[ `Ok of unit|`Dead|`Intr|`Timeout ]Lwt.t;pause:unit->unit Lwt.t}
let rec run e=function
|P.Return value->Lwt.return value
|P.Arg(index,next)->run e(next(e.arg index))
|P.Clock next->run e(next(e.clock()))
|P.Realtime_ns next->run e(next(e.realtime_ns()))
|P.Real next->run e(next(e.real()))
|P.Seconds(value,next)->run e(next(e.seconds value))
|P.Micros(value,next)->run e(next(e.micros value))
|P.Timespec(address,next)->run e(next(e.timespec address))
|P.Write_ts(address,value,next)->e.write_ts address value;run e next
|P.Write64(address,value,next)->e.write64 address value;run e next
|P.Write32(address,value,next)->e.write32 address value;run e next
|P.Zero(address,byte,length,next)->e.zero address byte length;run e next
|P.Free next->run e(next(e.free()))
|P.Random(length,next)->run e(next(e.random length))
|P.Poke(address,data,next)->e.poke address data;run e next
|P.Uname(address,next)->e.uname address;run e next
(* Terminal maps carry only the Source mapper, releasing unrelated effects. *)
|P.Wait(deadline,map)->Lwt.map(fun reply->map(match reply with `Intr->true|_->false))(e.wait deadline)
|P.Pause map->Lwt.map map(e.pause())
