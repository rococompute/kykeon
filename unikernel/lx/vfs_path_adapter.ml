(* Individual native storage operations; all path decisions are Source-owned. *)
module P=Vfs_path
let strings={P.length=String.length;get=String.get;text_sub=String.sub}
let rec scan state=match P.split_step strings state with P.Scan_more next->scan next|P.Scan_done parts->parts
let split path=scan(P.split_start strings path)
let normalize ~cwd path=P.normalize_parts(split(P.absolute strings cwd path))
type('n,'h,'c)operations={root:'n;kind:'n->'h P.view;find:'h->string->'n option;
 replace:'h->string->'n->unit;allocate:int->'h;make:'h->int->'n;clock:unit->'c;
 set_mtime:'n->'c->unit;error:int->exn;classify:exn->int option}
let rec interpret ops=function
 |P.Return result->result|P.Error code->raise(ops.error code)|P.Failure message->failwith message
 |P.Kind(node,next)->interpret ops(next(ops.kind node))
 |P.Find(table,name,next)->interpret ops(next(ops.find table name))
 |P.Replace(table,name,node,next)->ops.replace table name node;interpret ops(next())
 |P.Allocate(capacity,next)->interpret ops(next(ops.allocate capacity))
 |P.Make(table,mode,next)->interpret ops(next(ops.make table mode))
 |P.Clock next->interpret ops(next(ops.clock()))
 |P.Set_mtime(node,time,next)->ops.set_mtime node time;interpret ops(next())
 |P.Split(path,next)->interpret ops(next(split path))
 |P.Normalize(cwd,path,next)->interpret ops(next(normalize ~cwd path))
 |P.Resolve(follow,depth,cwd,path,next)->interpret ops(P.resolve_start ops.root follow depth cwd path next)
 |P.Mkdir(path,next)->interpret ops(P.mkdir_start ops.root path next)
 |P.Catch(body,handler)->(try interpret ops(body())with exn->match ops.classify exn with Some code->interpret ops(handler code)|None->raise exn)
let resolve ops ?(follow=true)?(depth=0)~cwd path=interpret ops(P.resolve_start ops.root follow depth cwd path(fun pair->P.Return pair))
let lookup ops ?(follow=true)~cwd path=interpret ops(P.lookup_start ops.root follow cwd path)
let parent ops ~cwd path=interpret ops(P.parent_start cwd path)
let entries ops dir=interpret ops(P.entries_start dir)
let add ops dir name node=interpret ops(P.add_start dir name node(fun()->P.Return()))
let mkdir_p ops path=interpret ops(P.mkdir_start ops.root path(fun node->P.Return node))
let install ops path node=interpret ops(P.install_start path node)
