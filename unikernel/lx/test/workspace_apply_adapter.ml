(* Live storage and standard callback scopes; protocol and VFS callbacks
   invoke the separately checked Source bridges. *)
module P=Workspace_apply
type('n,'h,'k,'c,'e)operations={parse:string->'e list;parts:string->string list;
 entry_path:'e->string;entry_mode:'e->int;entry_data:'e->string option;
 allocate:int->'h;make_directory:'h->int->'n;kind:'n->'k*'h P.view;
 mode:'n->int;set_mode:'n->int->unit;set_kind:'n->'k->unit;now:unit->'c;set_time:'n->'c->unit;
 entries:'n->'h;find:'h->string->'n option;member:'h->string->bool;add:'h->string->'n->unit;
 add_file:'n->string->'n->unit;remove:'h->string->unit;new_file:int->string->'n;
 lookup:string->'n option;install:string->'n->unit;
 fold:'h->(string->string list->string list)->string list->string list;
 iter:'h->(string->'n->unit)->unit}
let rec removal ops=function P.Removal_done names->names
 |P.Removal_member(table,name,next)->removal ops(next(ops.member table name))
let rec interpret ops=function
 |P.Done->()|P.Failed message->failwith message
 |P.Parse(bytes,next)->interpret ops(next(ops.parse bytes))
 |P.Parts(path,next)->interpret ops(next(ops.parts path))
 |P.Entry_path(entry,next)->interpret ops(next(ops.entry_path entry))
 |P.Entry_mode(entry,next)->interpret ops(next(ops.entry_mode entry))
 |P.Entry_data(entry,next)->interpret ops(next(ops.entry_data entry))
 |P.Allocate(capacity,next)->interpret ops(next(ops.allocate capacity))
 |P.Make_directory(table,mode,next)->interpret ops(next(ops.make_directory table mode))
 |P.Kind(node,next)->interpret ops(next(ops.kind node))
 |P.Mode(node,next)->interpret ops(next(ops.mode node))
 |P.Set_mode(node,mode,next)->ops.set_mode node mode;interpret ops(next())
 |P.Set_kind(node,kind,next)->ops.set_kind node kind;interpret ops(next())
 |P.Now next->interpret ops(next(ops.now()))
 |P.Set_time(node,time,next)->ops.set_time node time;interpret ops(next())
 |P.Entries(node,next)->interpret ops(next(ops.entries node))
 |P.Find(table,name,next)->interpret ops(next(ops.find table name))
 |P.Member(table,name,next)->interpret ops(next(ops.member table name))
 |P.Add(table,name,node,next)->ops.add table name node;interpret ops(next())
 |P.Add_file(dir,name,node,next)->ops.add_file dir name node;interpret ops(next())
 |P.Remove(table,name,next)->ops.remove table name;interpret ops(next())
 |P.New_file(mode,data,next)->interpret ops(next(ops.new_file mode data))
 |P.Lookup(path,next)->interpret ops(next(ops.lookup path))
 |P.Install(path,node,next)->ops.install path node;interpret ops(next())
 |P.Fold_removed(current,fresh,top,next)->let names=ops.fold current(fun name before->removal ops(P.removal_start fresh top name before))[]in interpret ops(next names)
 |P.Iterate(table,callback,next)->ops.iter table(fun name node->interpret ops(callback name node));interpret ops(next())
 |P.Update(top,current,fresh,next)->interpret ops(P.update_start top current fresh next)
let apply ops root bytes=interpret ops(P.start root bytes)
