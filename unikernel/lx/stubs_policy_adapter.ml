(* Primitive strings and Buffer storage. Grammar, loops and matching are Source. *)
module P=Stubs_policy
type rule=P.rule={prefix:string list;rc:int;out:string;err:string}
let native:P.intrinsics={length=String.length;code=(fun text position->Char.code text.[position]);
 substring=String.sub;trim=String.trim;split=String.split_on_char;integer=int_of_string_opt;contains=String.contains}
type 'b operations={buffer:int->'b;add:'b->int->unit;contents:'b->string}
let storage={buffer=Buffer.create;add=(fun buffer code->Buffer.add_char buffer(Char.chr code));contents=Buffer.contents}
let run_with ?(native=native) ops action=
 let rec loop=function
 |P.Done result->result
 |P.Buffer(capacity,next)->loop(next(ops.buffer capacity))
 |P.Add(buffer,value,next)->ops.add buffer value;loop(next())
 |P.Contents(buffer,next)->loop(next(ops.contents buffer))
 |phase->loop(P.step native phase)
 in loop action
let unescape_with ?(native=native) ops text=match run_with ~native ops(P.unescape native text(fun text->P.Done(P.Text text)))with P.Text text->text|_->assert false
let cut_with ?(native=native) ops separator text=match run_with ~native ops(P.cut native separator text(fun value->P.Done(P.Cut value)))with P.Cut value->value|_->assert false
let parse_line_with ?(native=native) ops text=match run_with ~native ops(P.parse_line native text(fun value->P.Done(P.Parsed value)))with P.Parsed value->value|_->assert false
let unescape=unescape_with storage
let cut=cut_with storage
let parse_line=parse_line_with storage
let matches=P.matches
let find=P.find
let git_args=P.git_args native

(* Native VFS, logging callback and Lwt boundaries. Source decides all order,
   rule selection, path construction, parse traversal and installation. *)
let runtime_native:P.runtime_intrinsics={P.strings=native;basename=Filename.basename;dirname=Filename.dirname;
 concat=String.concat;format_record=(fun status cwd joined->Printf.sprintf "%d\t%s\t%s\n"status cwd joined);
 format_missing=(fun name->Printf.sprintf "sh: %s: command not found (kykeon: this unikernel has no %s; nothing ran)\n"name name)}
type ('n,'h) runtime_operations={
 lookup:string->'n option;is_file:'n->bool;read:'n->string Lwt.t;parse:string->rule option;
 bytes:string->'h;size:'n->int;write:'n->int->'h->int->int Lwt.t;
 mkdir:string->unit;write_file:string->string->unit;debug:(unit->string)->unit;
 head:string list->string;make:string->int->'n;install:string->'n->unit;
}
let run_runtime_with ?(native=runtime_native) ops action=
 let open Lwt.Infix in
 let rec loop=function
 |P.Runtime_done result->Lwt.return result
 |P.Runtime_bind(first,next)->loop first >>=fun result->loop(next result)
 |P.Runtime_map(first,next)->let promise=loop first in promise >>=fun result->Lwt.catch(fun()->loop(next result))Lwt.fail
 |P.Runtime_lookup(path,next)->loop(next(ops.lookup path))
 |P.Runtime_is_file(node,next)->loop(next(ops.is_file node))
 |P.Runtime_read node->ops.read node >|=fun text->P.Runtime_text text
 |P.Runtime_parse(line,next)->loop(next(ops.parse line))
 |P.Runtime_bytes(line,next)->loop(next(ops.bytes line))
 |P.Runtime_size(node,next)->loop(next(ops.size node))
 |P.Runtime_write(node,offset,data,count)->ops.write node offset data count >|=fun amount->P.Runtime_amount amount
 |P.Runtime_mkdir(path,next)->ops.mkdir path;loop(next())
 |P.Runtime_write_file(path,line,next)->ops.write_file path line;loop(next())
 |P.Runtime_debug(render,next)->ops.debug render;loop(next())
 |P.Runtime_head(words,next)->loop(next(ops.head words))
 |P.Runtime_make(name,mode,next)->loop(next(ops.make name mode))
 |P.Runtime_install(path,node,next)->ops.install path node;loop(next())
 |phase->loop(P.runtime_step native phase)
 in loop action
let runtime_storage={
 lookup=(fun path->Vfs.lookup ~cwd:"/"path);is_file=(fun node->match node.Vfs.kind with Vfs.File _->true|_->false);
 read=Vfs.read_string;parse=parse_line;bytes=Bytes.of_string;size=Vfs.size;
 write=(fun node offset data count->Vfs.write_bytes node offset data 0 count);
 mkdir=(fun path->ignore(Vfs.mkdir_p path));write_file=Vfs.write_file;
 debug=(fun render->Logs.debug(fun m->m "stub: %s"(render())));head=List.hd;
 make=(fun name mode->Vfs.mk(Vfs.Builtin name)mode);install=Vfs.install;
}
let file_rules()=let open Lwt.Infix in run_runtime_with runtime_storage(P.file_rules runtime_native()) >|=function P.Runtime_rules rules->rules|_->assert false
let record ~cwd argv status=let open Lwt.Infix in run_runtime_with runtime_storage(P.record runtime_native cwd argv status) >|=function P.Runtime_unit->()|_->assert false
let run ~cwd argv ~stdin:_=let open Lwt.Infix in run_runtime_with runtime_storage(P.run runtime_native cwd argv) >|=function P.Runtime_reply reply->Option.map(fun((status,output),error)->status,output,error)reply|_->assert false
let install()=let open Lwt.Infix in run_runtime_with runtime_storage(P.install runtime_native()) >|=function P.Runtime_unit->()|_->assert false
