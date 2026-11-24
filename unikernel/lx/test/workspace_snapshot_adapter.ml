(* Preserve native root/file/children maps, sequential map_s and live storage. *)
open Lwt.Infix
module P=Workspace_snapshot
type('n,'h)operations={guest_only:string list;lookup:string->'n option;kind:'n->'h P.view;
 fold:'h->(string->string list->string list)->string list->string list;
 sort:string list->string list;find:'h->string->'n;size:'n->int;read:'n->string Lwt.t;
 mode:'n->int;length:string->int;print:int->string;encode:string list->string}
type state={mutable count:int;mutable total:int}
let rec mapped ops state=function
 |P.Mapped_done entries->entries|P.Mapped_failed message->failwith message
 |P.Mapped_length(text,next)->mapped ops state(next(ops.length text))
 |P.Mapped_total next->mapped ops state(next state.total)
 |P.Mapped_set_total(total,next)->state.total<-total;mapped ops state(next())
 |P.Mapped_mode(node,next)->mapped ops state(next(ops.mode node))
 |P.Mapped_flatten(children,next)->mapped ops state(next(List.concat children))
let rec walk ops state=function
 |P.Walk_count next->walk ops state(next state.count)
 |P.Walk_set_count(count,next)->state.count<-count;walk ops state(next())
 |P.Walk_kind(node,next)->walk ops state(next(ops.kind node))
 |P.Walk_names(table,rel,next)->walk ops state(next(ops.fold table(fun name before->P.name_step ops.guest_only rel name before)[]))
 |P.Walk_sort(names,next)->walk ops state(next(ops.sort names))
 |P.Walk_find(table,name,next)->walk ops state(next(ops.find table name))
 |P.Walk_size(node,next)->walk ops state(next(ops.size node))
 |P.Walk_read(node,map)->ops.read node >|=fun text->mapped ops state(map text)
 |P.Walk_children(names,callback,map)->Lwt_list.map_s(fun name->walk ops state(callback name))names >|=fun children->mapped ops state(map children)
 |P.Walk_descend(rel,node)->walk ops state(P.walk_start rel node)
 |P.Walk_failed message->Lwt.fail_with message
let rec serialize ops=function
 |P.Serialized_print(mode,next)->serialize ops(next(ops.print mode))
 |P.Serialized_encode fields->ops.encode fields
let rec root ops state=function
 |P.Root_lookup(path,next)->root ops state(next(ops.lookup path))
 |P.Root_kind(node,next)->root ops state(next(ops.kind node))
 |P.Root_walk(program,map)->walk ops state program >|=fun entries->serialize ops(map entries)
 |P.Root_failed message->Lwt.fail_with message
let snapshot ops path=let state={count=P.zero;total=P.zero}in root ops state(P.start path)
