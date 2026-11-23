(* The complete frozen Shell and current production Shell share the existing
   primitive trace prefix. No reference command policy is repeated here.
   These callers deliberately differ by a tail call versus Fun.id: bytecode
   must preserve the original command frame, while native drops dead inputs. *)
module O=Ocaml_shell_scope_reference
module N=Shell_scope_production
module T=Shell_scope_trace
let ensure message ok=if not ok then failwith message
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let bytecode=match Sys.backend_type with Sys.Bytecode->true|Sys.Native->false|Sys.Other name->failwith("unsupported test backend: "^name)
let show_triples values=String.concat","(List.map(fun(a,b,c)->Printf.sprintf"%b/%b/%b"a b c)values)
let show_flags flags=String.concat"/"(Array.to_list(Array.map string_of_bool flags))

module Phases=struct
let seen=ref[]
let[@inline never] invoke original tail arguments event=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/directory");Vfs.write_file "/source""true\n";
 let marker=Bytes.create 2048 in let wi=weak marker in
 let stdout text=T.record "stdout"[text];Lwt.return_unit and stderr text=T.record "stderr"[text];Lwt.return_unit in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return""in
 let run=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","one";"Z","two";"OLDPWD","/directory"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={O.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  T.hook:=(fun name->if name=event then begin Gc.full_major();Gc.full_major();seen:=(wi(),wo(),ws())::!seen end);
  (fun()->O.command io arguments~stdin out)
 else
  let io=N.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","one";"Z","two";"OLDPWD","/directory"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={N.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  T.hook:=(fun name->if name=event then begin Gc.full_major();Gc.full_major();seen:=(wi(),wo(),ws())::!seen end);
  (fun()->N.command io arguments~stdin out)in
 if tail then run()else Fun.id(run())
let sample original tail arguments event=
 seen:=[];let result=invoke original tail arguments event in
 (* This wake-up limit belongs only to the fake test scheduler. *)
 let rounds=ref 0 in while Lwt.is_sleeping result && !rounds<20 do incr rounds;Lwt.wakeup_paused()done;
 let status=match Lwt.state result with Lwt.Return status->status|Lwt.Fail error->raise error|Lwt.Sleep->failwith "phase fixture did not settle"in
 T.hook:=(fun _->());status,List.rev !seen

let all=true,true,true
let absent=false,false,false
let output=false,true,false
let state=false,false,true
let fold=false,true,true
let case ?(status=0) arguments event native bc=arguments,event,status,native,bc
let cases=[
 case ["printenv";"A"] "string byte" fold all;
 case ["printenv";"A"] "stdout" fold fold;
 case ["printenv";"A";"Z"] "stdout" fold fold;
 case ["printenv"] "unlines" output all;
 case ["printenv"] "stdout" absent all;
 case ["printenv";"-0"] "string byte" fold all;
 case ["printenv";"-0"] "stdout" absent all;
 case ["set"] "quote" output all;
 case ["set"] "unlines" output all;
 case ["set"] "stdout" absent all;
 case ["set";"--";"a"] "set arguments" state all;
 case ["export"] "unlines" output all;
 case ["export"] "stdout" absent all;
 case ["export";"A=value"] "assign builtin" state all;
 case ~status:1 ["local"] "stderr" absent output;
 case ["env";"A=value"] "is assignment" all all;
 case ["env";"A=value"] "assignment parts" all all;
 case ["env"] "stdout" absent all;
 case ["cd";"/directory"] "resolve" fold all;
 case ["cd";"/directory"] "set variable" fold all;
 case ["cd";"/directory"] "put cwd" fold all;
 case ["cd";"-"] "stdout" absent all;
 case ~status:1 ["cd";"/missing"] "stderr" absent output;
 case ["source";"/source"] "resolve" all all;
 case ~status:1 ["source";"/missing"] "stderr" absent output;
 case ~status:2 ["source"] "stderr" absent output;
]
let run()=
 List.iter(fun(arguments,event,status,native,bc)->List.iter(fun tail->
  let before=sample true tail arguments event and after=sample false tail arguments event in
  let label=Printf.sprintf"%s@%s tail=%b"(String.concat" "arguments)event tail in
  if before<>after then begin
   Printf.eprintf"%s raw=%s Source=%s\n%!"label(show_triples(snd before))(show_triples(snd after));
   failwith"Scope callback phase/provider lifetime differs"end;
  let expected=if bytecode then(if tail then bc else all)else native in
  ensure(label^": raw fixture returned wrong status")(fst before=status);
  ensure(label^": raw callback did not run")(snd before<>[]);
  ensure(label^": raw backend lifetime sensitivity changed")(List.for_all((=)expected)(snd before))
 )[false;true])cases;
 Printf.printf"PASS: 52 raw/public Scope callback phase comparisons, with genuine tail/ordinary caller sensitivity.\n%!"
end

module Pending_output=struct
let handles=ref(fun()->[||])
let snapshots=ref[]
let[@inline never] sample name=Gc.full_major();Gc.full_major();snapshots:=(name,(!handles)())::!snapshots
let[@inline never] invoke original tail words=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/directory");
 let input_marker=Bytes.create 2048 and error_marker=Bytes.create 2048 in
 let wi=weak input_marker and we=weak error_marker in
 let argv=List.map(fun s->Bytes.to_string(Bytes.of_string s))words in let wa=weak argv in
 let stdin()=ignore(Sys.opaque_identity input_marker);Lwt.return""in
 let stdout _=sample "stdout";fst(Lwt.task())in
 let stderr _=sample "stderr";ignore(Sys.opaque_identity error_marker);fst(Lwt.task())in
 let run=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","one";"Z","two";"OLDPWD","/directory"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={O.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->[|wi();wo();ws();we();wa()|]);(fun()->O.command io argv~stdin out)
 else
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","one";"Z","two";"OLDPWD","/directory"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={N.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->[|wi();wo();ws();we();wa()|]);(fun()->N.command io argv~stdin out)in
 if tail then run()else Fun.id(run())
let sample_run original tail words=
 snapshots:=[];let promise=invoke original tail words in ensure"raw output/body fixture did not stay pending"(Lwt.is_sleeping promise);sample "pending";
 Lwt.cancel promise;sample "canceled";ignore(Sys.opaque_identity promise);List.rev !snapshots

type kind=Display|Named_fold|Error
let cases=[
 ["set"],Display;["export"],Display;["printenv"],Display;
 ["printenv";"A"],Named_fold;["printenv";"A";"Z"],Named_fold;
 ["printenv";"-0"],Display;["local"],Error;["cd";"-"],Display;
 ["cd";"/missing"],Error;["cd";"/directory/notdir"],Error;
 ["source"],Error;["source";"/missing"],Error;["env"],Display;
]
let empty=[|false;false;false;false;false|]
let named=[|false;true;true;true;false|]
let run()=
 List.iter(fun(words,kind)->List.iter(fun tail->
  let before=sample_run true tail words and after=sample_run false tail words in
  let label=Printf.sprintf"pending %s tail=%b"(String.concat" "words)tail in
  if before<>after then begin
   List.iter(fun(name,values)->List.iter(fun(stage,flags)->Printf.eprintf"%s %s %s=%s\n%!"label name stage(show_flags flags))values)["raw",before;"Source",after];
   failwith"Scope output/pending/cancel provider lifetime differs"end;
  let callback=if bytecode then
   if not tail then[|true;true;true;true;true|]else match kind with
   |Display->[|true;true;true;true;true|]|Named_fold->named|Error->[|false;true;false;true;false|]
   else match kind with Display->empty|Named_fold->named|Error->[|false;false;false;true;false|]in
  let stage=match kind with Error->"stderr"|_->"stdout"in
  let pending=match kind with Named_fold->named|_->empty in
  ensure(label^": raw backend callback/pending/cancel sensitivity changed")
   (before=[stage,callback;"pending",pending;"canceled",empty])
 )[false;true])cases;
 Printf.printf"PASS: 26 raw/public Scope output/pending/cancel comparisons, including unused stderr and original argv.\n%!"
end

module Environment_arguments=struct
let snapshots=ref[]
let handles=ref(fun()->[||])
let[@inline never] invoke original tail=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);
 let marker=Bytes.create 2048 in let wi=weak marker in
 let word=Bytes.to_string(Bytes.of_string("X="^String.make 65536 'v'))in
 let argv=["env";word;"probe"]in let ww=weak word and wa=weak argv in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return""in
 let stdout _=Lwt.return_unit and stderr _=Lwt.return_unit in
 let run=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","one"]~action:(fun ~cwd:_ _ ~stdin:_->T.record "body"[];fst(Lwt.task()))()in
  let out={O.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->[|wi();wo();ws();ww();wa()|]);
  (fun()->O.command io argv~stdin out)
 else
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","one"]~action:(fun ~cwd:_ _ ~stdin:_->T.record "body"[];fst(Lwt.task()))()in
  let out={N.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->[|wi();wo();ws();ww();wa()|]);
  (fun()->N.command io argv~stdin out)in
 T.hook:=(fun name->if List.mem name["is assignment";"assignment parts";"put environment";"put environment done";"body"]then begin Gc.full_major();Gc.full_major();snapshots:=(name,(!handles)())::!snapshots end);
 if tail then run()else Fun.id(run())
let sample original tail=
 snapshots:=[];let promise=invoke original tail in
 T.hook:=(fun _->());ensure"raw output/body fixture did not stay pending"(Lwt.is_sleeping promise);
 Gc.full_major();Gc.full_major();snapshots:=("pending",(!handles)())::!snapshots;
 Lwt.cancel promise;Gc.full_major();Gc.full_major();snapshots:=("canceled",(!handles)())::!snapshots;
 ignore(Sys.opaque_identity promise);List.rev !snapshots

let run()=
 List.iter(fun tail->
  let before=sample true tail and after=sample false tail in
  if before<>after then begin
   List.iter(fun(name,values)->List.iter(fun(stage,flags)->Printf.eprintf"env argv tail=%b %s %s=%s\n%!"tail name stage(show_flags flags))values)["raw",before;"Source",after];
   failwith"Scope environment preparation/recursive-command argv lifetime differs"end;
  let parsing=if bytecode then[|true;true;true;true;true|]else[|true;true;true;true;false|]in
  let install=if bytecode then[|true;true;true;true;true|]else[|true;true;true;false;false|]in
  let body=if bytecode then(if tail then[|true;true;true;false;false|]else[|true;true;true;true;true|])else[|false;true;true;false;false|]in
  let pending=[|false;true;true;false;false|]and canceled=[|false;false;false;false;false|]in
  ensure"raw env argv phase sensitivity changed"
   (before=["is assignment",parsing;"is assignment",parsing;"assignment parts",parsing;
    "put environment",install;"put environment done",install;"body",body;"pending",pending;"canceled",canceled])
 )[false;true];
 Printf.printf"PASS: 2 raw/public Scope env preparation/body/pending/cancel word/argv comparisons.\n%!"
end

let ()=Phases.run();Pending_output.run();Environment_arguments.run()
