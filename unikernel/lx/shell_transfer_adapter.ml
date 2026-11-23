(* Mutable VFS storage and generic live table iteration. *)
module P=Shell_transfer
type ('n,'h,'b,'d,'k,'m) clone_effects={
 view:'n->('h,'b,'d,'k)P.clone_view;table_size:'h->int;create_table:int->'h;
 iter:(string->'n->unit)->'h->unit;replace:'h->string->'n->unit;
 mode:'n->int;subbytes:'b->int->'b;
 make_directory:'h->int->'n;make_memory:'b->int->int->'n;make_disk:'d->int->'n;make_other:'k->int->'n;
 get_mtime:'n->'m;put_mtime:'n->'m->unit;
}
type 'n clone_result=Node of 'n|Done
let rec execute_clone effects=function
 |P.Clone_return node->Node node|P.Clone_done->Done
 |P.Clone_start(node,next)->let copied=copy effects node in execute_clone effects(next copied)
 |P.Clone_view(node,next)->execute_clone effects(next(effects.view node))
 |P.Clone_table_size(table,next)->execute_clone effects(next(effects.table_size table))
 |P.Clone_create_table(size,next)->let table=effects.create_table size in execute_clone effects(next table)
 |P.Clone_iter(table,each,next)->effects.iter(fun name node->match execute_clone effects(each name node)with Done->()|Node _->assert false)table;execute_clone effects next
 |P.Clone_replace(table,name,node,next)->effects.replace table name node;execute_clone effects next
 |P.Clone_mode(node,next)->execute_clone effects(next(effects.mode node))
 |P.Clone_subbytes(data,size,next)->let data=effects.subbytes data size in execute_clone effects(next data)
 |P.Clone_make_directory(table,mode,next)->let node=effects.make_directory table mode in execute_clone effects(next node)
 |P.Clone_make_memory(data,size,mode,next)->let node=effects.make_memory data size mode in execute_clone effects(next node)
 |P.Clone_make_disk(data,mode,next)->let node=effects.make_disk data mode in execute_clone effects(next node)
 |P.Clone_make_other(kind,mode,next)->let node=effects.make_other kind mode in execute_clone effects(next node)
 |P.Clone_get_mtime(node,next)->execute_clone effects(next(effects.get_mtime node))
 |P.Clone_put_mtime(node,value,next)->effects.put_mtime node value;execute_clone effects next
and copy effects node=match execute_clone effects(P.clone_begin node(fun copied->P.Clone_return copied))with Node copied->copied|Done->assert false

open Lwt.Infix
type ('n,'h,'m) effects={
 lookup:string->'n option;kind:'n->P.node_class;resolve:follow:bool->string->'n*string;
 parent:string->'n*string;is_vfs_error:exn->bool;absolute:string->string;
 basename:string->string;join:string->string->string;
 entries:'n->'h;find:'h->string->'n option;remove:'h->string->unit;add:'n->string->'n->unit;
 copy:'n->'n;now:unit->'m;mtime:'n->'m->unit;report:string->unit Lwt.t;
}
let rec execute effects=function
 |P.Transfer_done status->Lwt.return status
 |P.Transfer_report(text,status)->effects.report text>|=fun()->status
 |P.Transfer_lookup(path,next)->execute effects(next(effects.lookup path))
 |P.Transfer_kind(node,next)->execute effects(next(effects.kind node))
 |P.Transfer_resolve(follow,path,next)->let found=try Some(effects.resolve~follow path)with error when effects.is_vfs_error error->None in execute effects(next found)
 |P.Transfer_parent(path,next)->let found=try Some(effects.parent path)with error when effects.is_vfs_error error->None in execute effects(next found)
 |P.Transfer_absolute(path,next)->execute effects(next(effects.absolute path))
 |P.Transfer_basename(path,next)->execute effects(next(effects.basename path))
 |P.Transfer_join(directory,name,next)->execute effects(next(effects.join directory name))
 |P.Transfer_entries(directory,next)->execute effects(next(effects.entries directory))
 |P.Transfer_find(table,name,next)->execute effects(next(effects.find table name))
 |P.Transfer_remove(table,name,next)->effects.remove table name;execute effects next
 |P.Transfer_add(directory,name,node,next)->effects.add directory name node;execute effects next
 |P.Transfer_copy(node,next)->let copied=effects.copy node in execute effects(next copied)
 |P.Transfer_now next->execute effects(next(effects.now()))
 |P.Transfer_mtime(node,value,next)->effects.mtime node value;execute effects next
 |P.Transfer_install(plan,source,node,directory,name,status,next)->execute effects(P.install_node plan source node directory name status next)
 |P.Transfer_sources(plan,destination,directory,remaining,status)->execute effects(P.sources_step plan destination directory remaining status)
 |P.Transfer_source(plan,destination,directory,source,status,next)->Lwt.apply(fun()->execute effects(P.source_start plan destination directory source status))()>>=fun status->execute effects(next status)
let run effects name args=execute effects(P.transfer_start name args)
