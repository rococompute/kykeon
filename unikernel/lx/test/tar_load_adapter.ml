(* Individual native block/string/VFS primitives; preserve the original bind,
   final map and Vfs.Err-only protection region around each installation. *)
module P=Tar_load
type ('device,'node,'time) operations={
 native:'time P.intrinsics0;size:'device->int;read:'device->int->int->string Lwt.t;
 normalize:string->string;protect:(unit->unit)->unit;mkdir:string->'node;
 mode:'node->int->unit;make:P.kind->int->'node;mtime:'node->'time->unit;
 lookup:string->'node option;install:string->'node->unit;
}
let load_with ops device=
 let rec install=function
 |P.Install_mkdir(path,next)->install(next(ops.mkdir path))
 |P.Install_mode(node,mode,next)->ops.mode node mode;install(next())
 |P.Install_make(kind,mode,next)->install(next(ops.make kind mode))
 |P.Install_mtime(node,time,next)->ops.mtime node time;install(next())
 |P.Install_lookup(path,next)->install(next(ops.lookup path))
 |P.Install_link(path,node,next)->ops.install path node;install(next())
 |P.Install_done->()
 in
 let rec run=function
 |P.Tar_go(device,offset,count,pending)->run(P.Tar_size(device,offset,count,pending,ops.size device))
 |P.Tar_read(device,offset,length,next)->Lwt.bind(ops.read device offset length)(fun text->run(next text))
 |P.Tar_normalize(path,next)->run(next(ops.normalize path))
 |P.Tar_install(plan,next)->ops.protect(fun()->install plan);run(next())
 |P.Tar_done count->Lwt.return count
 |action->run(P.step0 ops.native action)
 in Lwt.map(fun count->count)(run(P.load_start device))
