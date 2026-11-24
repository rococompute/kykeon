(* Individual VFS primitives. Only the original scrutinees catch VFS errors. *)
module P=Shell_mutation
open Lwt.Infix
type ('n,'h,'m) effects={
 lookup:string->'n option;parent:string->'n*string;absolute:string->string;mkdir_p:string->'n;
 is_vfs_error:exn->bool;entries:'n->'h;member:'h->string->bool;find:'h->string->'n;
 kind:'n->'h P.kind;length:'h->int;remove:'h->string->unit;create_table:int->'h;make_node:'h->int->'n;
 now:unit->'m;mtime:'n->'m->unit;add:'n->string->'n->unit;write:string->string->unit Lwt.t;report:string->unit Lwt.t;
}
let rec execute effects=function
 |P.Done status->Lwt.return status
 |P.Report(message,status)->effects.report message>|=fun()->status
 |P.Fold config->let plan=P.select config in let paths=config.P.paths_of in Lwt_list.fold_left_s(fun status path->execute effects(P.item plan status path))0 paths
 |P.Lookup(path,next)->execute effects(next(effects.lookup path))
 |P.Parent(path,next)->let result=try Some(effects.parent path)with error when effects.is_vfs_error error->None in execute effects(next result)
 |P.Mkdir_parents(path,next)->let success=try ignore(effects.mkdir_p(effects.absolute path));true with error when effects.is_vfs_error error->false in execute effects(next success)
 |P.Entries(node,next)->execute effects(next(effects.entries node))
 |P.Member(table,name,next)->execute effects(next(effects.member table name))
 |P.Find(table,name,next)->execute effects(next(effects.find table name))
 |P.Kind(node,next)->execute effects(next(effects.kind node))
 |P.Length(table,next)->execute effects(next(effects.length table))
 |P.Remove_entry(table,name,next)->effects.remove table name;execute effects next
 |P.Create_table(size,next)->let table=effects.create_table size in execute effects(next table)
 |P.Make_node(table,mode,next)->let node=effects.make_node table mode in execute effects(next node)
 |P.Now next->execute effects(next(effects.now()))
 |P.Mtime(node,time,next)->effects.mtime node time;execute effects next
 |P.Add(directory,name,node,next)->effects.add directory name node;execute effects next
 |P.Write(path,data,status)->effects.write path data>|=fun()->status
let run effects operation name args=execute effects(P.start operation name args)
