open Lwt.Infix
module P=Shell_paths
module A=Shell_paths_adapter
module O=Ocaml_shell_paths_reference
let checked_core e = {P.path_strings=e.A.strings;normalize=e.normalize;resolve_root=e.resolve_root;
  is_vfs_error=e.is_vfs_error}
let checked_canonical e ~missing path = P.canonical (checked_core e) missing path
let checked_run e name args = P.run {P.core=checked_core e.A.core;max_missing=e.maximum;
  lookup=e.lookup;view=e.view;stdout=e.stdout;stderr=e.stderr} name args
let ()=if Array.length Sys.argv=3 && Sys.argv.(1)="--large-path"then begin
 let count=int_of_string Sys.argv.(2)in let values=List.init count(fun _->"part")in
 Gc.full_major();let before=Gc.allocated_bytes()in
 if P.count_parts values 0<>count then failwith"tail path count changed";
 let counted=Gc.allocated_bytes()-.before in if counted>1048576. then failwith"path count allocated per component";
 let text=P.append_remaining"/missing"values in
 if String.length text<>8+5*count || not(String.starts_with~prefix:"/missing/part"text)then failwith"large missing suffix changed";
 let allocated=Gc.allocated_bytes()-.before in if allocated>float_of_int(40*count+1048576)then failwith"missing suffix join became quadratic";
 Printf.printf"paths large probe: components=%d count_allocated=%.0f joined_allocated=%.0f\n%!"count counted allocated;exit 0
end
let[@inline never] normalized_context engine=
 let marker=Bytes.make(1024*1024)'a'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let normalize _=if Bytes.length(Sys.opaque_identity marker)=1024*1024 then"leaf"else"bad"in
 let resolve_root _=Gc.full_major();Gc.full_major();if Weak.check weak 0 then failwith"canonical walk retained normalization context";"resolved"in
 engine normalize resolve_root
let identity_probes ()=
 List.iter(fun engine->if normalized_context engine<>Some"resolved"then failwith"context release changed canonical value")
 [(fun normalize resolve_root->O.raw_canonical~normalize~resolve_root~missing:0"input");
  (fun normalize resolve_root->checked_canonical{A.strings=A.native_strings;normalize;resolve_root;is_vfs_error=(function Vfs.Err _->true|_->false)}~missing:0"input")];
 List.iter(fun engine->
  let strings=A.native_strings in
  List.iter(fun raw->let input=Bytes.unsafe_to_string(Bytes.of_string raw)in
   let core={A.strings;normalize=(fun _->input);resolve_root=(fun _->assert false);is_vfs_error=(function Vfs.Err _->true|_->false)}in
   match engine core~missing:0"input"with Some root when root="/" && root!=input->()|_->failwith"empty/root canonical identity changed"
  )["";"/";"///"];
  let resolved=Bytes.unsafe_to_string(Bytes.of_string"opaque/result")in
  let core={A.strings;normalize=(fun _->"leaf");resolve_root=(fun _->resolved);is_vfs_error=(function Vfs.Err _->true|_->false)}in
  (match engine core~missing:0"input"with Some value when value==resolved->()|_->failwith"unchanged resolved string was copied");
  List.iter(fun path->let requested=ref None in
   let core={core with A.normalize=(fun _->path);resolve_root=(fun candidate->requested:=Some candidate;raise(Vfs.Err 2))}in
   match engine core~missing:1"input",!requested with Some value,Some requested when value==requested->()|_->failwith"empty missing suffix copied candidate"
  )["leaf";"leaf///"]
 )[O.canonical;A.canonical;checked_canonical];
 List.iter(fun candidate->let candidate=Bytes.unsafe_to_string(Bytes.of_string candidate)in
  List.iter(fun remaining->let expected=List.fold_left(fun value item->if value="/"then"/"^item else value^"/"^item)candidate remaining in
   let actual=P.append_remaining candidate remaining in
   if expected<>actual || (expected==candidate)<>(actual==candidate)then failwith"root/single/empty suffix value or alias changed"
  )[[];["child"];["one";"two"];["/"];["one";"/";"\000"]]
 )["";"/";"/root";"root/"];
 List.iter(fun item->let item=Bytes.unsafe_to_string(Bytes.of_string item)in
  List.iter(fun engine->let calls=ref[]in
   let native={A.native_strings with P.split=(fun value->calls:=value::!calls;if value="path"then[item]else[])}in
   let result=engine native~base:"base""path"in
   if result!=item || List.rev !calls<>["path";"base"]then failwith"relative singleton alias or split callback order changed"
  )[O.relative;(fun native~base path->P.relative native base path)]
 )["opaque";"."];
 Printf.printf"shell paths: empty/root/single suffix, canonical/relative string identities and split ordering passed\n%!"
let ()=if Array.length Sys.argv=2 && Sys.argv.(1)="--identity-paths"then(identity_probes();exit 0)
exception Native_error of int
let context=Lwt.new_key()
type world={mutable cwd:string;events:string list ref;pending:(unit->unit)Queue.t;output:Buffer.t;errors:Buffer.t;mutable changed:bool;mutable base:string option}
let make~mode~fault~kind~mutation fixture=
 Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 16);
 ignore(Vfs.mkdir_p"/dir/sub");ignore(Vfs.mkdir_p"/alt/sub");
 List.iter(fun path->Vfs.install path(Vfs.new_file"data"))["/file";"/dir/sub/file";"/alt/sub/file"];
 List.iter(fun(path,target)->Vfs.install path(Vfs.mk(Vfs.Symlink target)0o777))
 ["/link","/dir/sub";"/rel","dir/sub";"/broken","absent";"/loop","/loop";"/root-link","/"];
 let events=ref[]and remaining=ref fault and pending=Queue.create()in
 let world={cwd=(match fixture mod 3 with 0->"/"|1->"/dir"|_->"/dir/sub");events;pending;output=Buffer.create 32;errors=Buffer.create 32;changed=false;base=None}in
 let failure()=if kind mod 3=0 then Failure"path primitive fault"else if kind mod 3=1 then Vfs.Err 5 else Invalid_argument"path primitive fault"in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(failure())|Some n->remaining:=Some(n-1)in
 let after event=if kind>=3 then log(event^":written")in
 let native={P.split=(fun text->log("split:"^text);let values=String.split_on_char '/'text in if mutation=4 then world.cwd<-"/alt";values);
  drop=(fun index text->log(Printf.sprintf"drop:%d:%s"index text);let base=Cmd.drop index text in world.base<-Some base;base)}in
 let core={A.strings=native;
  normalize=(fun path->log("normalize:"^path^":"^world.cwd);let absolute=Vfs.normalize~cwd:world.cwd path in if mutation=1 then world.cwd<-"/alt";absolute);
  resolve_root=(fun path->log("resolve-root:"^path);match Vfs.resolve~cwd:"/"path with
   |_,real->if mutation=2 && not world.changed then begin world.changed<-true;Vfs.install"/dir/sub"(Vfs.mk(Vfs.Symlink"/alt/sub")0o777)end;real
   |exception error->if mutation=3 then world.cwd<-"/alt";raise error);
  is_vfs_error=(fun error->log("classify:"^Printexc.to_string error);match error with Vfs.Err _->true|_->false)}in
 let output name buffer text=
  log(name^":"^text);
  let action()=Buffer.add_string buffer text;
   if mutation=5 then begin world.cwd<-"/alt";Vfs.install"/dir/sub/file"(Vfs.mk(Vfs.Symlink"../alt")0o777)end;
   (match world.base with Some base when mutation=6 && String.length base>=3->Bytes.blit_string"alt"0(Bytes.unsafe_of_string base)(String.length base-3)3|_->());after name in
  match mode with 0->action();Lwt.return_unit|1->let p,w=Lwt.wait()in Queue.add(fun()->try action();Lwt.wakeup w()with error->Lwt.wakeup_exn w error)pending;p
  |2->Lwt.fail(Failure"output rejected")|3->raise(Failure"output threw")|_->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"output rejected"))pending;p in
 let effects={A.core;maximum=max_int;
  lookup=(fun path->log("lookup-unfollowed:"^path^":"^world.cwd);Vfs.lookup~follow:false~cwd:world.cwd path);
  view=(fun(node:Vfs.node)->match node.kind with Vfs.Symlink target->P.Path_symlink target|_->P.Path_other);
  stdout=output"stdout"world.output;stderr=output"stderr"world.errors}in world,effects
let fs()=
 let nodes=ref[]and seen=Hashtbl.create 16 in
 let rec visit(node:Vfs.node)=if not(Hashtbl.mem seen node.ino)then begin Hashtbl.add seen node.ino();
  let shape=match node.kind with Vfs.Dir table->let values=List.sort compare(List.of_seq(Hashtbl.to_seq table))in List.iter(fun(_,node)->visit node)values;`Dir(List.map(fun(name,(node:Vfs.node))->name,node.ino)values)
   |Vfs.Symlink target->`Link target|Vfs.File{data=Vfs.Mem{b;size}}->`File(Bytes.to_string b,size)|_->`Other in
  nodes:=(node.ino,node.mode,shape)::!nodes end in visit Vfs.root;List.sort compare !nodes
let snapshot world result=
 let outcome=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise p->match Lwt.state p with Lwt.Return rc->"Return:"^string_of_int rc|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
 outcome,world.cwd,fs(),List.rev !(world.events),Buffer.contents world.output,Buffer.contents world.errors,Option.map(fun text->Bytes.to_string(Bytes.of_string text))world.base,Queue.length world.pending
let observe world start=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in let states=ref[snapshot world result]in
 while not(Queue.is_empty world.pending)do let resolve=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver:"^Printexc.to_string error)::!(world.events));states:=snapshot world result::!states done;List.rev !states
let checked=ref 0
let check ?(mode=0)?fault?(kind=0)?(mutation=0)?(fixture=0)name args=
 incr checked;
 let old,oe=make~mode~fault~kind~mutation fixture in let expected=observe old(fun()->O.run oe name args)in
 let fresh,ne=make~mode~fault~kind~mutation fixture in let actual=observe fresh(fun()->checked_run ne name args)in
 if expected<>actual then failwith(Printf.sprintf"paths mismatch #%d name=%s args=%s mode=%d fixture=%d fault=%s kind=%d mutation=%d old=%s new=%s"!checked name(String.concat"|"args)mode fixture(match fault with None->"none"|Some n->string_of_int n)kind mutation(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let helper_checked=ref 0
let helper ?fault?(kind=0)?(mutation=0)?(fixture=0)missing path=
 incr helper_checked;
 let run engine=let world,effects=make~mode:0~fault~kind~mutation fixture in
  let result=try`Value(engine effects.A.core~missing path)with error->`Thrown(Printexc.to_string error)in result,world.cwd,fs(),List.rev !(world.events)in
 let old=run O.canonical and fresh=run checked_canonical in
 if old<>fresh then failwith(Printf.sprintf"canonical mismatch #%d missing=%d path=%S fault=%s kind=%d mutation=%d"!helper_checked missing path(match fault with None->"none"|Some n->string_of_int n)kind mutation)
let ()=
 let files=["";"/";".";"..";"file";"dir";"dir/sub/file";"link/file";"rel/file";"broken/child";"loop";"root-link/file";"missing";"missing/child";"file/child";"/link/../file";"//dir///sub//";"../file";"/\000"]in
 List.iter(fun path->List.iter(fun missing->List.iter(fun fixture->List.iter(fun mutation->helper~fixture~mutation missing path)[0;1;2;3;4])[0;1;2])[min_int;-1;0;1;2;max_int])files;
 List.iter(fun path->List.iter(fun kind->for fault=0 to 20 do helper~kind~fault 1 path done)[0;1;2;3;4;5])files;
 let arguments=List.map(fun path->[path])files@[
  [];["-m";"missing/child"];["-e";"missing"];["-f";"missing"];["-s";"link/file"];["-ms";"missing/child"];
  ["-efm";"missing/child"];["-q";"missing"];["--";"missing";"file"];
  ["--relative-to=/dir";"/dir/sub/file";"/file"];["--relative-to=dir";"/dir/sub/file";"/dir/sub/file"];
  ["--relative-to=";"/dir/sub/file"];["--relative-base=/dir";"/dir/sub/file"];
  ["--relative-to=/dir";"--relative-to=/alt";"link";"file"];
  ["--relative-to";"file"];["--relative-base";"file"];["--";"--relative-to=/dir";"file"];
  ["link";"file";"broken";"missing"];["-f";"missing/child";"link/file";"missing"];["-e";"file/child";"file"]]in
 List.iter(fun name->List.iter(fun args->List.iter(fun fixture->List.iter(fun mutation->check~fixture~mutation name args)[0;1;2;3;4;5;6])[0;1;2])arguments)["realpath";"readlink"];
 List.iter(fun name->List.iter(fun args->List.iter(fun kind->for fault=0 to 35 do List.iter(fun mode->check~kind~fault~mode name args)[0;1]done)[0;1;2;3;4;5])arguments)["realpath";"readlink"];
 List.iter(fun name->List.iter(fun args->List.iter(fun mode->check~mode name args)[0;1;2;3;4])arguments)["realpath";"readlink"];
 let random=Random.State.make[|73;845|]in let atoms=files@["-m";"-e";"-f";"-s";"-q";"-ms";"--";"--relative-to=/dir";"--relative-to=dir";"--relative-base=/dir";"--relative-to";"--relative-to="]in
 for _=1 to 5000 do let args=List.init(Random.State.int random 8)(fun _->List.nth atoms(Random.State.int random(List.length atoms)))in
  check~mode:(Random.State.int random 2)~fixture:(Random.State.int random 3)~mutation:(Random.State.int random 7)(if Random.State.bool random then"realpath"else"readlink")args done;
 Printf.printf"shell paths: %d command and %d canonical outputs/states/effects/fault/async phase comparisons passed\n%!"!checked !helper_checked

let ()=identity_probes()

let ()=
 let paths=["";"/";".";"..";"/one";"one";"one/two";"/one/two";"/one/other";"../target";"//one///two//";"one\000/two"]in
 let count=ref 0 in
 List.iter(fun base->List.iter(fun path->incr count;let native=A.native_strings in
  if O.relative native~base path<>P.relative native base path then failwith"lexical relative path mismatch"
 )paths)paths;
 Printf.printf"shell paths: %d lexical relative cases matched\n%!"!count

let ()=
 let run engine=let world,effects=make~mode:0~fault:None~kind:0~mutation:0 0 in
  let pending,_=Lwt.task()in let calls=ref 0 and stdout=effects.A.stdout in
  let effects={effects with A.stdout=(fun text->incr calls;if !calls=2 then pending else stdout text)}in
  let result=engine effects"realpath"["file";"link";"missing"]in let before=snapshot world(`Promise result)in
  Lwt.cancel result;before,snapshot world(`Promise result)in
 if run O.run<>run checked_run then failwith"pending output cancellation changed path prefix/continuation";
 Printf.printf"shell paths: pending output cancellation stops later files with previous effects intact\n%!"

let ()=
 List.iter(fun count->let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--large-path";string_of_int count|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"large path probe failed"
 )[10000;1000000]

let ()=
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);ignore(Vfs.mkdir_p"/dir/sub");Vfs.install"/dir/sub/file"(Vfs.new_file"data");Vfs.install"/file"(Vfs.new_file"data");
 Vfs.install"/link"(Vfs.mk(Vfs.Symlink"/dir/sub")0o777);Vfs.install"/broken"(Vfs.mk(Vfs.Symlink"absent")0o777);
 let output=Buffer.create 32 and errors=Buffer.create 32 in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun fd text->Buffer.add_string(if fd=2 then errors else output)text;Lwt.return_unit)
  ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 List.iter(fun(missing,path,expected)->if Shell.canonical io~missing path<>expected then failwith"public canonical helper changed")
 [0,"/link/file",Some"/dir/sub/file";1,"/dir/no",Some"/dir/no";1,"/dir/no/deeper",None;max_int,"/dir/no/deeper",Some"/dir/no/deeper";1,"/broken",Some"/broken";0,"/link/../file",Some"/file"];
 if Shell.relative_to~base:"/dir/sub""/dir/other"<>"../other" || Shell.relative_to~base:"/dir/sub""../target"<>"../../../target"then failwith"public lexical relative helper changed";
 let run args=Buffer.clear output;Buffer.clear errors;let rc=Lwt_main.run(Shell.run io args)in rc,Buffer.contents output,Buffer.contents errors in
 if run["realpath";"-m";"--relative-to=/dir";"/missing/child";"/dir/sub/file"]<>(0,"../missing/child\nsub/file\n","")then failwith"production realpath output changed";
 if run["readlink";"broken";"file";"link"]<>(1,"absent\n/dir/sub\n","")then failwith"production readlink raw target/sticky failure changed";
 if run["readlink";"-sf";"/link/../missing"]<>(0,"/missing\n","")then failwith"production strip-only last-mode bypass changed";
 Printf.printf"shell paths: public helpers and production canonical/link/missing/relative/strip quirks passed\n%!"

let ()=
 List.iter(fun start->List.iter(fun values->let expected=List.fold_left(fun count _->count+1)start values in if P.count_parts values start<>expected then failwith"native-width component count wrapping differed")
 [ [];["a"];["a";"b"] ])[min_int;-1;0;max_int];
 Printf.printf"shell paths: native-width count wrapping matched\n%!"
