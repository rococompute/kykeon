(* One VFS primitive per request; layout and getter policy are Source-owned. *)
module P=Boot_layout
type 'n operations={mkdir:string->'n;set_mode:'n->int->unit;make:P.node_kind->int->'n;
 install:string->'n->unit;lookup:string->'n option;write:string->string->unit;
 broker:unit->string;nameserver:unit->string;dirname:string->string}
let rec interpret ops=function
 |P.Done->()
 |P.Mkdir(path,next)->interpret ops(next(ops.mkdir path))
 |P.Set_mode(node,mode,next)->ops.set_mode node mode;interpret ops(next())
 |P.Make(kind,mode,next)->interpret ops(next(ops.make kind mode))
 |P.Install(path,node,next)->ops.install path node;interpret ops(next())
 |P.Lookup(path,next)->interpret ops(next(ops.lookup path))
 |P.Write(path,text,next)->ops.write path text;interpret ops(next())
 |P.Broker next->interpret ops(next(ops.broker()))
 |P.Nameserver next->interpret ops(next(ops.nameserver()))
 |P.Dirname(path,next)->interpret ops(next(ops.dirname path))
let run ops names=interpret ops(P.start names)
