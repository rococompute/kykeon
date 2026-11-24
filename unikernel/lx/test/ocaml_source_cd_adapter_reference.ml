(* Source and directory execution remaining at the native boundary. *)
module P=Shell_scope
type 'node source_effects={paths:'node P.path_effects;read:string->(string,string)result Lwt.t;
 positions:unit->string list;put_positions:string list->unit;script:string->int Lwt.t;
 returned:exn->int option;report:string->unit Lwt.t}
let source_output report text status=Lwt.map(fun()->status)(report text)
(* Prepare the same bind callback before invoking the read primitive. Its
   borrowed continuation and runner carry the native callback environment
   through error formatting, then leave before the terminal writer. *)
let source_callback canonical report run next result=
 match next(match result with Ok text->P.Source_text text|Error error->P.Source_error error)with
 |P.Source_report problem->
    let text,status=P.source_report canonical problem in
    ignore(Sys.opaque_identity(next,run));
    source_output report text status
 |other->run other
let source_runner effects=
 let {paths;read;positions;put_positions;script;returned;report}=effects in
 let canonical=paths.path_canonical in
 let output problem=let(text,status)=P.source_report canonical problem in Lwt.map(fun()->status)(report text)in
 let cleanup=function P.Source_cleanup_done->Lwt.return_unit
 |P.Source_cleanup_positions saved->put_positions saved;Lwt.return_unit in
 let catch error=match P.source_catch(returned error)error with
 |P.Source_return status->Lwt.return status|P.Source_rethrow error->Lwt.fail error in
 let rec run=function
 |P.Source_path(name,next)->run(next(P.path_lookup paths name))
 |P.Source_local(path,next)->run(next(paths.lookup(paths.cwd())path))
 |P.Source_read(path,next)->
    let callback=source_callback canonical report run next in
    Lwt.bind(read path)callback
 |P.Source_positions next->run(next(positions()))
 |P.Source_put_positions(values,next)->put_positions values;run(next())
 |P.Source_finally(text,arguments,saved)->Lwt.finalize(fun()->Lwt.catch(fun()->script text)catch)(fun()->cleanup(P.source_cleanup arguments saved))
 |P.Source_report problem->output problem
 in run
let source effects name arguments=
 let run=source_runner effects in
 run(P.source_start effects.paths.path_native effects.paths.path_canonical name arguments)
(* Source chooses the path/read/report action; only the synchronous path
   primitives run before the public command read/bind handoff. *)
let rec source_prepare effects current=match current with
 |P.Source_path(name,next)->source_prepare effects(next(P.path_lookup effects.paths name))
 |P.Source_local(path,next)->source_prepare effects(next(effects.paths.lookup(effects.paths.cwd())path))
 |other->other

type 'node cd_effects={cd_canonical:P.canonical;cd_environment:unit->(string*string)list;
 cd_cwd:unit->string;resolve:string->string->'node*string;directory:'node->bool;
 missing:exn->bool;set_variable:string->string->unit;put_cwd:string->unit;
 cd_stdout:string->unit Lwt.t;cd_stderr:string->unit Lwt.t}
let cd effects arguments=
 let{cd_canonical;cd_environment;cd_cwd;resolve;directory;missing;set_variable;put_cwd;cd_stdout;cd_stderr}=effects in
 let output plan=let{P.cd_stream;cd_text;cd_status}=P.cd_report cd_canonical plan in
  let write=match cd_stream with P.Scope_stdout->cd_stdout|P.Scope_stderr->cd_stderr in
  Lwt.map(fun()->cd_status)(write cd_text)in
 let rec run=function
 |P.Cd_done status->Lwt.return status
 |P.Cd_environment next->run(next(cd_environment()))
 |P.Cd_cwd next->run(next(cd_cwd()))
 |P.Cd_resolve(cwd,target,back)->(match resolve cwd target with
  |node,path->run(P.cd_after_resolve cd_canonical back target(P.Cd_resolved(node,path)))
  |exception error when missing error->run(P.cd_after_resolve cd_canonical back target P.Cd_noent))
 |P.Cd_directory(node,next)->run(next(directory node))
 |P.Cd_set_variable(key,value,next)->set_variable key value;run(next())
 |P.Cd_put_cwd(path,next)->put_cwd path;run(next())
 |P.Cd_report plan->output plan
 in run(P.cd_start cd_canonical arguments)

let output write text status=Lwt.map(fun()->status)(write text)
let rec cd_prepare (effects:'node cd_effects) current=match current with
 |P.Cd_environment next->cd_prepare effects(next(effects.cd_environment()))
 |P.Cd_cwd next->cd_prepare effects(next(effects.cd_cwd()))
 |P.Cd_resolve(cwd,target,back)->(match effects.resolve cwd target with
  |node,path->cd_prepare effects(P.cd_after_resolve effects.cd_canonical back target(P.Cd_resolved(node,path)))
  |exception error when effects.missing error->cd_prepare effects(P.cd_after_resolve effects.cd_canonical back target P.Cd_noent))
 |P.Cd_directory(node,next)->next(effects.directory node)
 |other->other
let cd_output canonical stdout stderr plan=
 let{P.cd_stream;cd_text;cd_status}=P.cd_report canonical plan in
 let write=match cd_stream with P.Scope_stdout->stdout|P.Scope_stderr->stderr in
 output write cd_text cd_status
let cd_resume effects initial=
 let{cd_canonical;cd_environment;cd_cwd;resolve;directory;missing;set_variable;put_cwd;cd_stdout;cd_stderr}=effects in
 let output plan=cd_output cd_canonical cd_stdout cd_stderr plan in
 let rec run=function
 |P.Cd_done status->Lwt.return status
 |P.Cd_environment next->run(next(cd_environment()))
 |P.Cd_cwd next->run(next(cd_cwd()))
 |P.Cd_resolve(cwd,target,back)->(match resolve cwd target with
  |node,path->run(P.cd_after_resolve cd_canonical back target(P.Cd_resolved(node,path)))
  |exception error when missing error->run(P.cd_after_resolve cd_canonical back target P.Cd_noent))
 |P.Cd_directory(node,next)->run(next(directory node))
 |P.Cd_set_variable(key,value,next)->set_variable key value;run(next())
 |P.Cd_put_cwd(path,next)->put_cwd path;run(next())
 |P.Cd_report plan->output plan
 in run initial
