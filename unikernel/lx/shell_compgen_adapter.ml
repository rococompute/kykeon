(* Native standard-library list primitives and the original terminal map. *)
module P=Shell_compgen
type operations={dash:string->bool;environment:unit->string list;functions:unit->string list;shell:string list;builtins:string list;
 append:string list->string list->string list;concat_map:(P.category->string list)->P.category list->string list;
 filter:(string->bool)->string list->string list;starts_with:string->string->bool;sort:string list->string list;
 render:string list->string;write:string->unit Lwt.t}
let rec names e=function
|P.Names_done value->value
|P.Environment next->names e(next(e.environment()))
|P.Functions_now next->names e(next(e.functions()))
|P.Append(left,right,next)->names e(next(e.append left right))
let rec run_action e=function
|P.Done value->Lwt.return value
|P.Write text->Lwt.map P.output_status(e.write text)
|P.Collect(kinds,next)->run_action e(next(e.concat_map(fun kind->names e(P.names e.shell e.builtins kind))kinds))
|P.Filter(prefix,names,next)->run_action e(next(e.filter(e.starts_with prefix)names))
|P.Sort(names,next)->run_action e(next(e.sort names))
|P.Render(names,next)->run_action e(next(e.render names))
let run e args=run_action e(P.start e.dash args)
