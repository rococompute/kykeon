(* Native scalar parsing/string folds, live storage, table callbacks and the
   original Lwt fold/map. The recursive and mode algorithms are Source. *)
open Lwt.Infix
module P=Shell_chmod
type 'n mode_effects={
 integer:string->int option;split:char->string->string list;length:string->int;get:string->int->char;drop:int->string->string;
 read:'n->int;put:'n->int->unit;directory:'n->bool;
 fold:(int->char->int)->int->string->int;
}
let rec mode : 'n 'a. 'n mode_effects -> ('n,'a) P.mode_action -> 'a =fun effects current->match current with
 |P.Mode_done value->value
 |P.Parse(text,next)->mode effects(next(effects.integer text))
 |P.Split(separator,text,next)->mode effects(next(effects.split separator text))
 |P.Length(text,next)->mode effects(next(effects.length text))
 |P.Get(text,index,next)->mode effects(next(effects.get text index))
 |P.Drop(index,text,next)->mode effects(next(effects.drop index text))
 |P.Read(node,next)->mode effects(next(effects.read node))
 |P.Put(node,value,next)->effects.put node value;mode effects(next())
 |P.Directory(node,next)->mode effects(next(effects.directory node))
 |P.Fold_perms(node,text,next)->let perms=effects.fold(fun before character->mode effects(P.permission node before character))0 text in mode effects(next perms)
 |P.Clauses(node,remaining,next)->mode effects(P.clauses_step node remaining next)
 |P.Who(node,clause,index,who,next)->mode effects(P.who_step node clause index who next)
let apply_mode effects spec node=mode effects(P.mode_start spec node)
type ('n,'h)effects={
 modes:'n mode_effects;options:string list->unit;resolve:string->'n;is_vfs_error:exn->bool;dummy:unit->'n;
 view:'n->'h option;iter:(string->'n->unit)->'h->unit;stderr:string->unit Lwt.t;
}
let rec tree effects=function
 |P.Tree_done->()
 |P.Tree_node(spec,recurse,node)->tree effects(P.tree_step spec recurse node)
 |P.Tree_mode(spec,node,next)->tree effects(next(apply_mode effects.modes spec node))
 |P.Tree_kind(node,next)->tree effects(next(effects.view node))
 |P.Tree_iter(table,child)->effects.iter(fun _ node->tree effects(child node))table
let rec execute effects=function
 |P.Done status->Lwt.return status
 |P.Options(args,next)->effects.options args;execute effects(next())
 |P.Fold(spec,recurse,files)->Lwt_list.fold_left_s(fun status path->execute effects(P.one_file spec recurse status path))0 files
 |P.Resolve(path,next)->let found=try Some(effects.resolve path)with error->if effects.is_vfs_error error then None else raise error in execute effects(next found)
 |P.Dummy next->execute effects(next(effects.dummy()))
 |P.Validate(spec,node,next)->execute effects(next(apply_mode effects.modes spec node))
 |P.Tree(action,status)->tree effects action;Lwt.return status
 |P.Error(text,status)->effects.stderr text>|=fun()->status
let run effects args=execute effects(P.start args)
