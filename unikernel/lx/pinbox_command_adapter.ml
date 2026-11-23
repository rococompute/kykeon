(* Individual primitive/service operations and the original Lwt bind/map ABI. *)
module P=Pinbox_command
type ('inbox,'json,'node,'entry) operations={
 out:string->unit Lwt.t;json:'inbox->string->string->string->('json,string)result Lwt.t;
 raw:'inbox->int->string->string->string->(int*string)Lwt.t;
 remember:string->unit Lwt.t;stdin:unit->string Lwt.t;
 lookup:string->string->'node P.node_kind;read:'node->string Lwt.t;
 normalize:string->string->string;directory_size:'node->int;
 archive:string->'entry list;mkdir:string->unit;new_file:int->string->'node;
 install:string->'node->unit;write:string->string->unit;
 checkout:string->(string*'entry list)Lwt.t;walk:string->'entry list Lwt.t;
 diff:'entry list->'entry list->string;
}
let run_with native ops failure usage cwd inbox args =
 let rec run=function
 |P.Command_done status->Lwt.return status
 |P.Command_bad message->raise(failure message)
 |P.Command_out(text,status)->Lwt.map(fun()->status)(ops.out text)
 |P.Command_json(inbox,meth,path,body,next)->Lwt.bind(ops.json inbox meth path body)
   (fun result->run(next(match result with Ok json->P.Inl json|Error message->P.Inr message)))
 |P.Command_raw(inbox,timeout,meth,path,body,next)->Lwt.bind(ops.raw inbox timeout meth path body)(fun value->run(next value))
 |P.Command_remember(id,next)->Lwt.bind(ops.remember id)(fun()->run(next()))
 |P.Command_stdin next->Lwt.bind(ops.stdin())(fun value->run(next value))
 |P.Command_lookup(cwd,path,next)->run(next(ops.lookup cwd path))
 |P.Command_read(node,next)->Lwt.bind(ops.read node)(fun value->run(next value))
 |P.Command_normalize(cwd,path,next)->run(next(ops.normalize cwd path))
 |P.Command_directory_size(node,next)->run(next(ops.directory_size node))
 |P.Command_archive(text,next)->run(next(ops.archive text))
 |P.Command_mkdir(path,next)->ops.mkdir path;run(next())
 |P.Command_new_file(mode,data,next)->run(next(ops.new_file mode data))
 |P.Command_install(path,node,next)->ops.install path node;run(next())
 |P.Command_write(path,data,next)->ops.write path data;run(next())
 |P.Command_checkout(id,next)->Lwt.bind(ops.checkout id)(fun(dir,base)->run(next dir base))
 |P.Command_walk(directory,next)->Lwt.bind(ops.walk directory)(fun current->run(next current))
 |P.Command_diff(base,current,next)->run(next(ops.diff base current))
 |action->run(P.step native action)
 in run(P.start native usage cwd inbox args)
let write_plan write = function None->()|Some(path,data)->write path data
let checkout_plan failure archive trim = function
 |P.Checkout_missing message->raise(failure message)
 |P.Checkout_parse(directory,tar)->let files=archive tar in trim directory,files

let view = function
 |None->P.Node_missing
 |Some({Vfs.kind=Vfs.File _;_}as node)->P.Node_file node
 |Some({Vfs.kind=Vfs.Dir _;_}as node)->P.Node_directory node
 |Some _->P.Node_other
let lookup cwd path = view(Vfs.lookup ~cwd path)
let read_file_with lookup read path =
 let rec run=function
 |P.File_none->Lwt.return_none
 |P.File_node node->Lwt.map Option.some(read node)
 |P.File_lookup(cwd,path,next)->run(next(lookup cwd path))
 in run(P.read_start path)

let need_id failure id=match P.identifier_check id with None->()|Some message->raise(failure message)
