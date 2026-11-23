(* Native strings, VFS operations and per-file promise scopes. *)
open Lwt.Infix
module P=Shell_paths
let native_strings={P.split=String.split_on_char '/';drop=Cmd.drop}
type canonical_effects={strings:P.strings;normalize:string->string;resolve_root:string->string;is_vfs_error:exn->bool}
type resolve_effects={resolve:string->string;classify:exn->bool}
let rec walk effects=function
 |P.Canonical_done value->value
 |P.Canonical_resolve(path,next)->let found=try Some(effects.resolve path)with error when effects.classify error->None in walk effects(next found)
 |P.Canonical_walk(missing,resolved,remaining)->walk effects(P.canonical_step missing resolved remaining)
 |P.Canonical_normalize _->assert false
let canonical effects~missing path=
 match P.canonical_start effects.strings missing path with
 |P.Canonical_normalize(path,next)->let absolute=effects.normalize path in
  let resolver={resolve=effects.resolve_root;classify=effects.is_vfs_error}in walk resolver(next absolute)
 |_->assert false
let relative~base path=P.relative native_strings base path
type 'n effects={core:canonical_effects;maximum:int;lookup:string->'n option;view:'n->P.node_view;stdout:string->unit Lwt.t;stderr:string->unit Lwt.t}
let rec execute effects=function
 |P.Path_done status->Lwt.return status
 |P.Path_sources(state,remaining,status)->execute effects(P.sources_step state remaining status)
 |P.Path_source(state,file,status,next)->Lwt.apply(fun()->execute effects(P.file_start state file status))()>>=fun status->execute effects(next status)
 |P.Path_lookup(file,next)->execute effects(next(effects.lookup file))
 |P.Path_view(node,next)->execute effects(next(effects.view node))
 |P.Path_normalize(file,next)->let path=effects.core.normalize file in execute effects(next path)
 |P.Path_canonical(missing,file,next)->let found=canonical effects.core~missing file in execute effects(next found)
 |P.Path_result(state,file,status,resolved)->execute effects(P.result_step effects.core.strings state file status resolved)
 |P.Path_output(text,status)->effects.stdout text>|=fun()->status
 |P.Path_error(text,status)->effects.stderr text>|=fun()->status
 |P.Path_silent_error status->Lwt.return_unit>|=fun()->status
let run effects name args=execute effects(P.start effects.core.strings effects.maximum name args)
