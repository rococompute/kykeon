(* Native scalar rendering, Buffer/VFS primitives, and the original fold/map
   boundaries. Formatting choices and live reads are checked Source policy. *)
open Lwt.Infix
module P=Shell_stat
type ('n,'b,'t) effects={
 strings:P.strings;resolve:follow:bool->string->'n;is_vfs_error:exn->bool;
 kind:'n->P.kind;size:'n->int;mode:'n->int;links:'n->int;inode:'n->int;mtime:'n->'t;
 time:string->'t->string;float:'t->string;decimal:int->string;octal:bool->int->string;permissions:'n->string;
 buffer:int->'b;add:'b->string->unit;char:'b->char->unit;contents:'b->string;length:string->int;
 stdout:string->unit Lwt.t;stderr:string->unit Lwt.t;
}
let rec execute effects=function
 |P.Done status->Lwt.return status
 |P.Fold(format,follow,args,files)->Lwt_list.fold_left_s(fun status path->execute effects(P.one_file effects.strings format follow args status path))0 files
 |P.Resolve(follow,path,next)->
  let found=try Some(effects.resolve~follow path)with error->if effects.is_vfs_error error then None else raise error in
  execute effects(next found)
 |P.Kind(node,next)->execute effects(next(effects.kind node))
 |P.Size(node,next)->execute effects(next(effects.size node))
 |P.Mode(node,next)->execute effects(next(effects.mode node))
 |P.Links(node,next)->execute effects(next(effects.links node))
 |P.Inode(node,next)->execute effects(next(effects.inode node))
 |P.Mtime(node,next)->execute effects(next(effects.mtime node))
 |P.Time(format,value,next)->execute effects(next(effects.time format value))
 |P.Float(value,next)->execute effects(next(effects.float value))
 |P.Decimal(value,next)->execute effects(next(effects.decimal value))
 |P.Octal(padded,value,next)->execute effects(next(effects.octal padded value))
 |P.Permissions(node,next)->execute effects(next(effects.permissions node))
 |P.Buffer_new(capacity,next)->execute effects(next(effects.buffer capacity))
 |P.Add(buffer,text,next)->effects.add buffer text;execute effects(next())
 |P.Char(buffer,character,next)->effects.char buffer character;execute effects(next())
 |P.Contents(buffer,next)->execute effects(next(effects.contents buffer))
 |P.Length(text,next)->execute effects(next(effects.length text))
 |P.Get(text,index,next)->execute effects(next(effects.strings.P.get text index))
 |P.Scan(context,index,next)->execute effects(P.scan_step context index next)
 |P.Output(error,text,status)->(if error then effects.stderr text else effects.stdout text)>|=fun()->status
let run effects args=execute effects(P.start effects.strings args)
