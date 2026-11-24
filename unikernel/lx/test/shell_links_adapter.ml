(* Resolve/parent catches apply only to the original scrutinee call. *)
module P=Shell_links
type('n,'f)operations={parse:string list->'f*string list;length:string list->int;lookup:string->'n option;directory:'n->bool;has:'f->char->bool;
 basename:string->string;join:string->string->string;parent:string->'n*string;exists:'n->string->bool;
 symlink:string->int->'n;resolve:string->'n;increment:'n->unit;add:'n->string->'n->unit;
 fail:string->int Lwt.t;recurse:string list->int Lwt.t}
let rec perform e=function
|P.Done->Lwt.return 0|P.Fail text->e.fail text|P.Recurse args->e.recurse args
|P.Parse(args,next)->perform e(next(e.parse args))
|P.Length(args,next)->perform e(next(e.length args))
|P.Lookup(path,next)->perform e(next(e.lookup path))
|P.Directory(node,next)->perform e(next(e.directory node))
|P.Flag(flags,flag,next)->perform e(next(e.has flags flag))
|P.Basename(path,next)->perform e(next(e.basename path))
|P.Join(path,name,next)->perform e(next(e.join path name))
|P.Parent(path,next)->let found=match e.parent path with result->Some result|exception Vfs.Err _->None in perform e(next found)
|P.Exists(dir,name,next)->perform e(next(e.exists dir name))
|P.New_link(target,mode,next)->perform e(next(e.symlink target mode))
|P.Resolve(path,next)->let found=match e.resolve path with result->Some result|exception Vfs.Err _->None in perform e(next found)
|P.Increment(node,next)->e.increment node;perform e next
|P.Add(dir,name,node,next)->e.add dir name node;perform e next
let run e args=perform e(P.start args)
