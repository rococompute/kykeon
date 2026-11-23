(* Frozen pre-native-library scope executor, test-only. *)
(* Live state primitives plus exact output-map/fold/finalize boundaries. *)
module P=Shell_scope
type environment_effects={
 native:P.intrinsics;canonical:P.canonical;
 environment:unit->(string*string)list;locals_empty:unit->bool;
 assign:string->string list->unit;set_arguments:string list->unit;
 put_environment:(string*string)list->unit;
 stdout:string->unit Lwt.t;stderr:string->unit Lwt.t;command:string list->int Lwt.t;
}
let run_environment effects initial=
 let {native;canonical;environment;locals_empty;assign;set_arguments;put_environment;stdout;stderr;command}=effects in
 let cleanup saved=put_environment saved;Lwt.return_unit in
 let display render values=Lwt.map(fun()->0)(stdout(render values))in
 let display_environment arguments values=Lwt.map(fun()->0)(stdout(P.environment_text native canonical arguments values))in
 (* The native printenv fold closes over io and the whole output record, but
    does not close over recursive command/stdin.  Keep this runner separate
    from the interpreter which owns those providers. *)
 let rec print_entry=function
 |P.Scope_done status->Lwt.return status
 |P.Scope_display render->let values=environment()in display render values
 |P.Scope_environment_display(arguments,values)->display_environment arguments values
 |P.Scope_environment next->print_entry(next(environment()))
 |P.Scope_output(which,text,status)->let output=match which with P.Scope_stdout->stdout|P.Scope_stderr->stderr in Lwt.map(fun()->status)(output text)
 |action->print_entry(P.step native canonical action)
 in
 let print_fold names=Lwt_list.fold_left_s(fun status name->print_entry(P.print_entry canonical name status))0 names in
 let rec run=function
 |P.Scope_done status->Lwt.return status
 |P.Scope_display render->let values=environment()in display render values
 |P.Scope_environment_display(arguments,values)->display_environment arguments values
 |P.Scope_output(which,text,status)->let output=match which with P.Scope_stdout->stdout|P.Scope_stderr->stderr in Lwt.map(fun()->status)(output text)
 |P.Scope_environment next->run(next(environment()))
 |P.Scope_locals_empty next->run(next(locals_empty()))
 |P.Scope_assign(name,arguments)->assign name arguments;Lwt.return 0
 |P.Scope_set_arguments arguments->set_arguments arguments;Lwt.return 0
 |P.Scope_put_environment(value,next)->put_environment value;run(next())
 |P.Scope_environment_finally(arguments,saved)->Lwt.finalize(fun()->command arguments)(fun()->cleanup(P.environment_cleanup saved))
 |P.Scope_print_fold names->print_fold names
 |action->run(P.step native canonical action)
 in run initial
(* These starts cannot install an environment or invoke a recursive command.
   Their synchronous formatting/assignment callbacks must therefore never
   retain the unrelated command provider, even before they return a promise. *)
type scoped_effects={
 native:P.intrinsics;canonical:P.canonical;environment:unit->(string*string)list;
 locals_empty:unit->bool;assign:string->string list->unit;set_arguments:string list->unit;
 stdout:string->unit Lwt.t;stderr:string->unit Lwt.t;
}
let scoped_effects(effects:environment_effects):scoped_effects={
 native=effects.native;canonical=effects.canonical;environment=effects.environment;
 locals_empty=effects.locals_empty;assign=effects.assign;set_arguments=effects.set_arguments;
 stdout=effects.stdout;stderr=effects.stderr;
}
let run_scoped(effects:scoped_effects)initial=
 let {native;canonical;environment;locals_empty;assign;set_arguments;stdout;stderr}=effects in
 (* Tailcalling after this environment read drops the state provider before
    Source invokes quote/unlines; only the borrowed values and output remain. *)
 let display render values=Lwt.map(fun()->0)(stdout(render values))in
 let display_environment arguments values=Lwt.map(fun()->0)(stdout(P.environment_text native canonical arguments values))in
 let rec run=function
 |P.Scope_done status->Lwt.return status
 |P.Scope_display render->let values=environment()in display render values
 |P.Scope_environment_display(arguments,values)->display_environment arguments values
 |P.Scope_output(which,text,status)->let output=match which with P.Scope_stdout->stdout|P.Scope_stderr->stderr in Lwt.map(fun()->status)(output text)
 |P.Scope_environment next->run(next(environment()))
 |P.Scope_locals_empty next->run(next(locals_empty()))
 |P.Scope_assign(name,arguments)->assign name arguments;Lwt.return 0
 |P.Scope_set_arguments arguments->set_arguments arguments;Lwt.return 0
 |P.Scope_print_fold names->Lwt_list.fold_left_s(fun status name->run(P.print_entry canonical name status))0 names
 |action->run(P.step native canonical action)
 in run initial
let export_scoped effects name arguments=run_scoped effects(P.export_start effects.native effects.canonical name arguments)
let set_scoped effects arguments=run_scoped effects(P.set_start effects.native arguments)
let printenv_scoped effects arguments=run_scoped effects(P.printenv_start effects.native arguments)
(* Tailcall out of the full-effects frame before initial policy can invoke a
   native predicate such as String.get while filtering printenv names. *)
let export effects name arguments=export_scoped(scoped_effects effects)name arguments
let set effects arguments=set_scoped(scoped_effects effects)arguments
let printenv effects arguments=printenv_scoped(scoped_effects effects)arguments
let environment effects arguments=run_environment effects(P.environment_start arguments)


type 'node path_effects={path_native:P.intrinsics;path_canonical:P.canonical;
 path_environment:unit->(string*string)list;cwd:unit->string;lookup:string->string->'node option}
let path_lookup effects name=
 let {path_native;path_canonical;path_environment;cwd;lookup}=effects in
 let rec run=function
 |P.Path_environment next->run(next(path_environment()))
 |P.Path_cwd next->run(next(cwd()))
 |P.Path_lookup(cwd,path,next)->run(next(lookup cwd path))
 |P.Path_done result->result
 |action->run(P.path_step path_canonical action)
 in run(P.path_start path_native path_canonical name)
type 'node source_effects={paths:'node path_effects;read:string->(string,string)result Lwt.t;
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
 |P.Source_path(name,next)->run(next(path_lookup paths name))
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
 |P.Source_path(name,next)->source_prepare effects(next(path_lookup effects.paths name))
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

(* Synchronous preparation runs before the public command tail boundary.
   Source action tags select the tail reporter/fold/finalizer or non-tail
   success continuation, preserving native and bytecode frame lifetimes. *)
let rec export_prepare (effects:scoped_effects) current=match current with
 |P.Scope_locals_empty next->export_prepare effects(next(effects.locals_empty()))
 |other->other
let output write text status=Lwt.map(fun()->status)(write text)
let rec environment_prepare (effects:environment_effects) current=match current with
 |P.Scope_environment next->environment_prepare effects(next(effects.environment()))
 |P.Scope_put_environment(value,next)->effects.put_environment value;environment_prepare effects(next())
 |P.Scope_env_options _|P.Scope_env_assign _->environment_prepare effects(P.step effects.native effects.canonical current)
 |other->other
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
