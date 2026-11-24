(* Primitive platform handles and the exact original bind/map boundaries. *)
open Lwt.Infix
module P=Boot_setup
type ('n,'a,'i,'d,'w,'u,'e) operations={
 network:unit->'n;set_network:'n->unit;allow:unit->string list;egress:string list->'a;set_allowed:'a->unit;
 memory:unit->unit;clock:unit->unit;trace:unit->bool;set_trace:bool->unit;
 info:unit->'i Lwt.t;sector:'i->int;sectors:'i->int;
 read:int->'u->(unit,'e)result Lwt.t;format_error:'e->string;
 disk:int->int->(int->'u->unit Lwt.t)->'d;set_disk:'d->unit;mount:'d->int Lwt.t;
 system:unit->unit;stubs:unit->unit Lwt.t;backend:unit->string;backend_parts:string->string list;
 integer:string->int;root:unit->string;token:unit->string;
 create_workspace:string->int->string->string->'w;fetch:'w->unit Lwt.t;
}
let rec read_with ops=function
 |P.Read_done->Lwt.return_unit
 |P.Read_request(index,buffer,next)->ops.read index buffer >>=fun result->read_with ops(next(match result with Ok()->P.Block_ok|Error error->P.Block_error error))
 |P.Read_format(error,next)->read_with ops(next(ops.format_error error))
 |P.Read_fail message->Lwt.fail_with message
let run_action_with ops finish action=
 let rec run=function
 |P.Setup_network next->run(next(ops.network()))
 |P.Setup_set_network(network,next)->ops.set_network network;run next
 |P.Setup_allow next->run(next(ops.allow()))
 |P.Setup_egress(entries,next)->run(next(ops.egress entries))
 |P.Setup_set_allowed(allowed,next)->ops.set_allowed allowed;run next
 |P.Setup_memory next->ops.memory();run next
 |P.Setup_clock next->ops.clock();run next
 |P.Setup_trace next->run(next(ops.trace()))
 |P.Setup_set_trace(trace,next)->ops.set_trace trace;run next
 |P.Setup_info next->ops.info() >>=fun info->run(next info)
 |P.Setup_sector(info,next)->run(next(ops.sector info))
 |P.Setup_sectors(info,next)->run(next(ops.sectors info))
 |P.Setup_disk(sector,size,next)->run(next(ops.disk sector size(fun index buffer->read_with ops(P.read_sectors index buffer))))
 |P.Setup_set_disk(disk,next)->ops.set_disk disk;run next
 |P.Setup_mount(disk,next)->ops.mount disk >>=fun count->run(next count)
 |P.Setup_system next->ops.system();run next
 |P.Setup_stubs next->ops.stubs() >>=fun()->run next
 |P.Setup_backend next->run(next(ops.backend()))
 |P.Setup_backend_parts(text,next)->run(next(ops.backend_parts text))
 |P.Setup_integer(text,next)->run(next(ops.integer text))
 |P.Setup_root next->run(next(ops.root()))
 |P.Setup_token next->run(next(ops.token()))
 |P.Setup_create_workspace(host,port,token,root,next)->run(next(ops.create_workspace host port token root))
 |P.Setup_fetch(workspace,next)->(ops.fetch workspace >|=fun()->Some workspace) >>=fun workspace->run(next workspace)
 |P.Setup_return_workspace(workspace,next)->Lwt.return workspace >>=fun workspace->run(next workspace)
 |P.Setup_fail message->failwith message
 |P.Setup_ready(size,count,workspace)->finish size count workspace
 |action->run(P.step action)
 in run action
let run ops finish=run_action_with ops finish P.start
