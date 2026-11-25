module F=Shell_scope_root_frozen
module S=Shell_scope_root_production
open Shell_io.Layout
let require name value=if not value then failwith name
module type Root=sig
 val scope_canonical:Shell_scope.canonical
 val scope_native:Shell_scope.intrinsics
 val scope_environment_effects:io->out->(string list->int Lwt.t)->Shell_scope.Environment.effects
 val scope_path_factory:(unit->(string*string)list)->(unit->string)->Vfs.node Shell_scope.path_effects
 val scope_path_effects:io->Vfs.node Shell_scope.path_effects
 val scope_source_effects:io->out->(string->int Lwt.t)->Vfs.node Shell_scope.Source.effects
end
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->if error!=F.fault then Printf.eprintf "original unexpected initialization failure: %s\n%!"(Printexc.to_string error);require "original initialization fault identity"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->if error!=S.fault then Printf.eprintf "Source unexpected initialization failure: %s\n%!"(Printexc.to_string error);require "Source initialization fault identity"(error==S.fault);Error(),List.rev !S.stages
 end
let owner()=Shell_io.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)
 ~cwd:"/"~env:["A","first"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let fields(c:Shell_scope.canonical)=[c.local_name;c.local_error;c.path_key;c.home_key;c.oldpwd_lookup;c.oldpwd_store;c.pwd_key;c.default_path;c.root_path;c.dot_path;c.source_missing_suffix;c.line_end;c.zero_end;c.zero_flag]
let ()=
 let sequence=["canonical";"native";"path-prepare"]in
 List.iter(fun failure->let a,old=initialize true failure and b,current=initialize false failure in
  require "preparation fault-prefix parity"(old=current&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original preparation stages"(old=sequence))(None::List.map Option.some sequence);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in let module Current=(val Result.get_ok b:Root)in
 let a2,_=initialize true None and b2,_=initialize false None in
 let module Old2=(val Result.get_ok a2:Root)in let module Current2=(val Result.get_ok b2:Root)in
 let lookup(module V:Root)=let environment()=[]and directory()="/"in
  (V.scope_path_factory environment directory).Shell_scope.lookup in
 require "lookup closure sharing across initialization"((lookup(module Old)==lookup(module Old2))=(lookup(module Current)==lookup(module Current2)));
 let expected=["local";"sh: local: can only be used in a function\n";"PATH";"HOME";"OLDPWD";"OLDPWD";"PWD";"/usr/bin:/bin";"/";".";": filename argument required\n";"\n";"\000";"-0"]in
 require "exact original canonical data"(fields Old.scope_canonical=expected&&fields Current.scope_canonical=expected);
 let alias_matrix values=List.map(fun left->List.map((==)left)values)values in
 require "canonical literal alias matrix"(alias_matrix(fields Old.scope_canonical)=alias_matrix(fields Current.scope_canonical));
 let io=owner()and output={o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let command_promise=Lwt.return 71 and script_promise=Lwt.return 73 in
 let command _=command_promise and script _=script_promise in
 let stages before(module V:Root)which failure=
  let events,fail=if before then F.stages,F.failure else S.stages,S.failure in events:=[];fail:=failure;
  let result=try
   (match which with 0->ignore(V.scope_environment_effects io output command)|1->ignore(V.scope_path_effects io)|_->ignore(V.scope_source_effects io output script));true
   with error->require "per-call preparation exact fault"(error==(if before then F.fault else S.fault));false in
  fail:=None;result,List.rev !events in
 List.iter(fun which->List.iter(fun fault->require "per-call preparation/fault stage parity"
  (stages true(module Old)which fault=stages false(module Current)which fault))
  [None;Some "environment-prepare";Some "environment";Some "path";Some "source-prepare";Some "read-prepare";Some "source"]) [0;1;2];
 let exercise(module V:Root)=
  let paths=V.scope_path_effects io and env=V.scope_environment_effects io output command
  and source=V.scope_source_effects io output script in
  require "root data identities in path/env/source"(paths.path_canonical==V.scope_canonical&&paths.path_native==V.scope_native&&env.canonical==V.scope_canonical&&env.native==V.scope_native&&source.paths.path_canonical==V.scope_canonical);
  require "command and script borrowed"(env.command==command&&source.script==script);
  let state=Shell_state.with_cwd(Shell_state.with_env io.state["A","changed"] )"/changed"in io.state<-state;
  require "live path state reads"(paths.path_environment()==state.Shell_state.state_env&&paths.cwd()==state.state_cwd);
  require "live environment state reads"(env.environment()==state.state_env);
  let positions=["one";"two"]in io.state<-Shell_state.with_pos io.state positions;
  require "live source positions borrowed"(source.positions()==positions);
  source.put_positions["replaced"];require "source mutation published"(io.state.state_pos=["replaced"]);
  env.assign "export"["A=assigned"];require "environment assignment published"(List.assoc "A"io.state.state_env="assigned");
  require "exact script promise"(source.script "source"==script "source");
  paths,env,source in
 ignore(exercise(module Old));ignore(exercise(module Current));
 let measure call=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do call()done;Gc.allocated_bytes()-.before in
 let compare name old current=let a=measure old and b=measure current in Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" allocation parity")(a=b)in
 compare "environment factory"(fun()->ignore(Sys.opaque_identity(Old.scope_environment_effects io output command)))(fun()->ignore(Sys.opaque_identity(Current.scope_environment_effects io output command)));
 compare "path factory"(fun()->ignore(Sys.opaque_identity(Old.scope_path_effects io)))(fun()->ignore(Sys.opaque_identity(Current.scope_path_effects io)));
 compare "source factory"(fun()->ignore(Sys.opaque_identity(Old.scope_source_effects io output script)))(fun()->ignore(Sys.opaque_identity(Current.scope_source_effects io output script)));
 print_endline "PASS: actual Scope root preparation/fault stages, literal data/aliases, state/callback identities, live fields/mutations and exact allocations."
